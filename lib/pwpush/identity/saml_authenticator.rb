# frozen_string_literal: true

module Pwpush
  module Identity
    # Builds the SP-initiated AuthnRequest and validates the IdP's SAMLResponse, per SPEC-0001
    # §4.5. Written against the real `ruby-saml` gem's documented API (OneLogin::RubySaml::
    # Settings/Authrequest/Response), lazy-required for the exact same reason as
    # LdapAuthenticator (see that file's comment) -- `ruby-saml` is NOT in this Gemfile either.
    #
    # Deliberately built directly on `ruby-saml`, not through `omniauth`/`omniauth-saml`/Devise's
    # `:omniauthable` module: that module requires the `omniauth` gem to already be loaded at the
    # moment `devise(*modules)` runs in app/models/user.rb, which would crash EVERY page (not just
    # SAML login) the instant this code is loaded without the gem installed. Going straight to
    # ruby-saml keeps the same lazy-reference/fails-closed safety property as the LDAP flow,
    # at the cost of giving up Devise/OmniAuth's built-in request-phase plumbing -- see
    # Users::SamlSessionsController for the plain controller that replaces it, and the Fase 3
    # scope note in docs/specs/0001-ldap-saml-sso-rbac.md for the full reasoning.
    #
    # Unverified: no gem to run this against. Signature/attribute API calls below (is_valid?,
    # name_id, name_id_format, attributes[]/attributes.multi) match ruby-saml's documented public
    # API as of this writing, but that has not been confirmed against a real installed version.
    class SamlAuthenticator
      # SPEC-0001 §4.7: reject any NameID format other than these two, so every provisioned
      # account is traceable back to a real, stable identity -- never "unspecified" with no
      # email guarantee.
      ALLOWED_NAME_ID_FORMATS = %w[
        urn:oasis:names:tc:SAML:1.1:nameid-format:emailAddress
        urn:oasis:names:tc:SAML:2.0:nameid-format:persistent
      ].freeze

      Result = Struct.new(:success?, :uid, :email, :groups, :raw_info, :error, keyword_init: true) do
        def self.failure(error)
          new(success?: false, error: error)
        end

        def self.success(uid:, email:, groups:, raw_info:)
          new(success?: true, uid: uid, email: email, groups: groups, raw_info: raw_info)
        end
      end

      # uuid: the AuthnRequest's own ID -- the caller (Users::SamlSessionsController#new) stashes
      # it in the session, then passes it back as expected_request_id on #process_response. Not
      # a hard requirement on its own (a nil expected_request_id just skips that one check, so
      # IdP-initiated SSO still works -- see #process_response), only one of two replay defenses;
      # see the ASSERTION_REPLAY_CACHE_PREFIX comment below for the one that matters regardless of
      # how the login started.
      AuthnRequestUrl = Struct.new(:url, :uuid, keyword_init: true)

      ASSERTION_REPLAY_CACHE_PREFIX = "pwpush:saml-assertion-seen:"
      DEFAULT_REPLAY_CACHE_TTL = 5.minutes

      # Fase 5: Single Logout. Same uuid/caller-stashes-it-for-later shape as AuthnRequestUrl --
      # see Users::SamlSessionsController#destroy_via_slo.
      LogoutRequestUrl = Struct.new(:url, :uuid, keyword_init: true)

      LogoutResult = Struct.new(:success?, :name_id, :response_url, :error, keyword_init: true) do
        def self.failure(error)
          new(success?: false, error: error)
        end

        def self.success(name_id: nil, response_url: nil)
          new(success?: true, name_id: name_id, response_url: response_url)
        end
      end

      def initialize(setting)
        @setting = setting
      end

      # The URL to redirect the browser to, to start SP-initiated login, plus the AuthnRequest's
      # own ID (for the caller to stash and later pass back as expected_request_id). nil if the
      # gem isn't installed -- the caller (Users::SamlSessionsController#new) must handle that.
      def authentication_request_url(callback_url)
        require "onelogin/ruby-saml"

        authn_request = OneLogin::RubySaml::Authrequest.new
        url = authn_request.create(saml_settings(callback_url))
        AuthnRequestUrl.new(url: url, uuid: authn_request.uuid)
      rescue LoadError
        nil
      end

      # expected_request_id: the ID of the AuthnRequest this SP sent, if this flow was SP-initiated
      # and the session still has it (ruby-saml skips the check entirely on nil, so this is not a
      # hard requirement -- see AuthnRequestUrl's comment above). Fase 4 pentest finding: a captured
      # valid SAMLResponse could otherwise be replayed, by the original recipient or anyone who
      # intercepts it, to open a brand new session for as long as the assertion stays within its
      # own validity window. #claim_assertion_once! below is the defense that matters regardless of
      # how the login started; this parameter only additionally catches a response being replayed
      # into the *same* SP-initiated flow it didn't come from.
      def process_response(saml_response_param, callback_url, expected_request_id: nil)
        require "onelogin/ruby-saml"

        response = OneLogin::RubySaml::Response.new(
          saml_response_param,
          settings: saml_settings(callback_url),
          matches_request_id: expected_request_id
        )
        return Result.failure(Array(response.errors).join("; ")) unless response.is_valid?

        unless ALLOWED_NAME_ID_FORMATS.include?(response.name_id_format)
          return Result.failure("unsupported NameID format: #{response.name_id_format.inspect}")
        end

        return Result.failure("this SAML assertion has already been used") unless claim_assertion_once!(response)

        email = response.attributes[setting.saml_attribute_email]
        return Result.failure("assertion has no #{setting.saml_attribute_email} attribute") if email.blank?

        groups = Array(response.attributes.multi(setting.saml_attribute_groups))

        Result.success(uid: response.name_id, email: email, groups: groups, raw_info: response.attributes.all.to_h)
      rescue LoadError
        Result.failure("the ruby-saml gem is not installed (run `bundle add ruby-saml`)")
      rescue => e
        Result.failure("#{e.class}: #{e.message}")
      end

      # Fase 5: SP-initiated Single Logout -- the URL to send the browser to so the IdP also ends
      # its own session (and, if it federates logout, any other SP's session for this user), plus
      # the LogoutRequest's own ID (stash it the same way as AuthnRequestUrl#uuid, for
      # #process_logout_response's expected_request_id). nil if the gem isn't installed, or SLO
      # isn't configured (see AuthenticationSetting#saml_slo_ready?) -- the caller falls back to
      # an ordinary local sign-out in either case.
      def logout_request_url(name_id, callback_url)
        require "onelogin/ruby-saml"
        return nil unless setting.saml_slo_ready?

        logout_request = OneLogin::RubySaml::Logoutrequest.new
        url = logout_request.create(saml_settings(callback_url, name_id: name_id))
        LogoutRequestUrl.new(url: url, uuid: logout_request.uuid)
      rescue LoadError
        nil
      end

      # Validates the IdP's reply to the LogoutRequest #logout_request_url built. The local
      # session is already gone by this point (cleared before redirecting to the IdP, same as any
      # SP-initiated SLO implementation -- the user is leaving the app either way, so there is no
      # session left to protect by waiting for this). This only confirms the IdP's own logout
      # actually succeeded, for the audit log.
      def process_logout_response(saml_response_param, callback_url, expected_request_id: nil)
        require "onelogin/ruby-saml"

        response = OneLogin::RubySaml::Logoutresponse.new(
          saml_response_param, saml_settings(callback_url), matches_request_id: expected_request_id
        )
        if response.validate
          LogoutResult.success
        else
          LogoutResult.failure(Array(response.errors).join("; "))
        end
      rescue LoadError
        LogoutResult.failure("the ruby-saml gem is not installed")
      rescue => e
        LogoutResult.failure("#{e.class}: #{e.message}")
      end

      # Parses an IdP-initiated (unsolicited) LogoutRequest, and builds the response URL to send
      # the browser back to the IdP with. Returns the asserted name_id so the caller
      # (Users::SamlSessionsController#slo_callback) can decide whether it matches the browser's
      # own current session before clearing it -- see that method's comment on why a mismatch
      # doesn't block clearing the session anyway.
      def process_logout_request(saml_request_param, callback_url)
        require "onelogin/ruby-saml"

        settings = saml_settings(callback_url)
        logout_request = OneLogin::RubySaml::SloLogoutrequest.new(saml_request_param, settings: settings)
        return LogoutResult.failure(Array(logout_request.errors).join("; ")) unless logout_request.is_valid?

        response_url = OneLogin::RubySaml::SloLogoutresponse.new.create(settings, logout_request.id)
        LogoutResult.success(name_id: logout_request.name_id, response_url: response_url)
      rescue LoadError
        LogoutResult.failure("the ruby-saml gem is not installed")
      rescue => e
        LogoutResult.failure("#{e.class}: #{e.message}")
      end

      private

      attr_reader :setting

      # True the first time a given assertion is seen; false on every replay. Keyed on the
      # assertion's own ID (signed, so an attacker cannot forge a fresh one without a valid
      # signature) rather than the outer Response ID, and rather than anything session-based, so
      # this holds regardless of whether the login was SP- or IdP-initiated, or whether the
      # replay targets the same session or a brand new one. Rails.cache's `unless_exist` makes
      # the check-and-set a single atomic operation -- two near-simultaneous replays can't both
      # read "not yet seen" and both get through.
      def claim_assertion_once!(response)
        assertion_id = response.assertion_id
        return true if assertion_id.blank? # nothing to key on; can't be the thing this guards against anyway

        ttl = begin
          remaining = response.not_on_or_after.to_i - Time.now.utc.to_i
          remaining.positive? ? remaining.seconds : DEFAULT_REPLAY_CACHE_TTL
        rescue
          DEFAULT_REPLAY_CACHE_TTL
        end

        Rails.cache.write("#{ASSERTION_REPLAY_CACHE_PREFIX}#{assertion_id}", true, unless_exist: true, expires_in: ttl)
      end

      def saml_settings(callback_url, name_id: nil)
        settings = OneLogin::RubySaml::Settings.new
        settings.assertion_consumer_service_url = callback_url
        settings.issuer = setting.saml_sp_entity_id
        settings.idp_sso_target_url = setting.saml_idp_sso_url
        settings.idp_slo_target_url = setting.saml_idp_slo_url
        settings.idp_cert = setting.saml_idp_cert
        settings.name_identifier_format = "urn:oasis:names:tc:SAML:1.1:nameid-format:emailAddress"
        settings.name_identifier_value = name_id if name_id
        settings
      end
    end
  end
end
