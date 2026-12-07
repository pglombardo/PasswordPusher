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

      # Raised instead of silently linking a new external identity to a pre-existing local
      # account, when AuthenticationSetting#jit_link_existing_accounts_by_email is off (the
      # default) -- see that column's migration for why this isn't done unconditionally.
      class ExistingAccountEmailCollision < StandardError; end

      def self.call(provider:, uid:, email:, groups: [], raw_info: {}, provider_key: nil)
        new(provider: provider, uid: uid, email: email, groups: groups, raw_info: raw_info, provider_key: provider_key).call
      end

      # provider_key: Fase 5 Multi-IdP -- a SamlIdentityProvider#slug, when this login came from
      # one of those rather than the original singleton SAML config (or LDAP/OIDC, which have no
      # Multi-IdP equivalent yet). Normalized to "" rather than left nil so a plain `User.create!`
      # write always matches ExternalIdentity's own "" default -- see that model's uniqueness
      # scope comment.
      def initialize(provider:, uid:, email:, groups: [], raw_info: {}, provider_key: nil)
        @provider = provider.to_s
        @uid = uid.to_s
        @email = email.to_s.downcase
        @groups = Array(groups)
        @raw_info = raw_info || {}
        @provider_key = provider_key.to_s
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

      attr_reader :provider, :uid, :email, :groups, :raw_info, :provider_key

      # Returns [identity, new_identity_created?].
      def find_or_create_identity!
        identity = ExternalIdentity.find_by(provider: provider, provider_key: provider_key, uid: uid)
        if identity
          identity.update!(raw_info: raw_info)
          return [identity, false]
        end

        user = find_existing_account_for_linking || create_local_user!
        created = ExternalIdentity.create!(user: user, provider: provider, provider_key: provider_key, uid: uid, raw_info: raw_info)
        [created, true]
      end

      # Fase 4 pentest finding: this used to be an unconditional `User.find_by(email: email)`,
      # silently linking a brand new external identity (fully asserted by the directory/IdP,
      # never verified against the local account it's about to take over) to any pre-existing
      # local User with a matching email -- a real account-takeover path if the directory lets a
      # user's own `mail`/email attribute be edited, or the IdP is compromised or misconfigured.
      # Now opt-in, off by default: see the jit_link_existing_accounts_by_email migration.
      #
      # Raises rather than logging an AuthenticationEvent itself: #call wraps this in a
      # transaction, so a write here would roll back right along with the raise. The caller
      # (Users::LdapSessionsController/Users::SamlSessionsController) logs it, outside that
      # transaction, in its rescue.
      def find_existing_account_for_linking
        existing = User.find_by(email: email)
        return nil unless existing
        return existing if AuthenticationSetting.current.jit_link_existing_accounts_by_email?

        raise ExistingAccountEmailCollision, "#{email} already belongs to an existing account"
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
