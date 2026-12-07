# frozen_string_literal: true

module Pwpush
  module Identity
    # Just-in-time provisioning shared by LDAP (Fase 2) and SAML (Fase 3): given a normalized
    # identity (provider + uid + email + groups), find-or-create the User and resync their Team
    # memberships. SPEC-0001 §3.4 / §4.1 (the JitProvisioner box both flows feed into).
    #
    # The input shape is deliberately a plain hash of keyword args, not omniauth's `auth` hash
    # directly -- Fase 2 doesn't depend on the `omniauth` gem at all (see
    # lib/pwpush/identity/ldap_authenticator.rb); Fase 3's SAML controller will translate
    # `request.env["omniauth.auth"]` into this same shape before calling here.
    class JitProvisioner
      Result = Struct.new(:user, :new_identity, keyword_init: true)

      def self.call(provider:, uid:, email:, groups: [], raw_info: {})
        new(provider: provider, uid: uid, email: email, groups: groups, raw_info: raw_info).call
      end

      def initialize(provider:, uid:, email:, groups: [], raw_info: {})
        @provider = provider.to_s
        @uid = uid.to_s
        @email = email.to_s.downcase
        @groups = Array(groups)
        @raw_info = raw_info || {}
      end

      def call
        ActiveRecord::Base.transaction do
          identity, new_identity = find_or_create_identity!
          user = identity.user

          AuthenticationEvent.create!(event: "jit_provision", provider: provider, user: user, uid: uid) if new_identity

          membership_changed = GroupMappingResolver.sync!(user: user, groups: groups)
          AuthenticationEvent.create!(event: "membership_sync", provider: provider, user: user, uid: uid) if membership_changed

          Result.new(user: user, new_identity: new_identity)
        end
      end

      private

      attr_reader :provider, :uid, :email, :groups, :raw_info

      # Returns [identity, new_identity_created?].
      def find_or_create_identity!
        identity = ExternalIdentity.find_by(provider: provider, uid: uid)
        if identity
          identity.update!(raw_info: raw_info)
          return [identity, false]
        end

        user = User.find_by(email: email) || create_local_user!
        created = ExternalIdentity.create!(user: user, provider: provider, uid: uid, raw_info: raw_info)
        [created, true]
      end

      # No usable local password (SPEC-0001 §3.4 point 1) -- same approach Devise+OmniAuth apps
      # use for externally-authenticated accounts. Pre-confirmed: the directory already vouched
      # for this person, a local email-confirmation step would be a pointless extra gate.
      def create_local_user!
        User.create!(
          email: email,
          password: SecureRandom.hex(32),
          confirmed_at: Time.current
        )
      end
    end
  end
end
