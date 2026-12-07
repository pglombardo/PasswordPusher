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

      def initialize(setting)
        @setting = setting
      end

      # The URL to redirect the browser to, to start SP-initiated login. nil if the gem isn't
      # installed -- the caller (Users::SamlSessionsController#new) must handle that.
      def authentication_request_url(callback_url)
        require "onelogin/ruby-saml"

        OneLogin::RubySaml::Authrequest.new.create(saml_settings(callback_url))
      rescue LoadError
        nil
      end

      def process_response(saml_response_param, callback_url)
        require "onelogin/ruby-saml"

        response = OneLogin::RubySaml::Response.new(saml_response_param, settings: saml_settings(callback_url))
        return Result.failure(Array(response.errors).join("; ")) unless response.is_valid?

        unless ALLOWED_NAME_ID_FORMATS.include?(response.name_id_format)
          return Result.failure("unsupported NameID format: #{response.name_id_format.inspect}")
        end

        email = response.attributes[setting.saml_attribute_email]
        return Result.failure("assertion has no #{setting.saml_attribute_email} attribute") if email.blank?

        groups = Array(response.attributes.multi(setting.saml_attribute_groups))

        Result.success(uid: response.name_id, email: email, groups: groups, raw_info: response.attributes.all.to_h)
      rescue LoadError
        Result.failure("the ruby-saml gem is not installed (run `bundle add ruby-saml`)")
      rescue => e
        Result.failure("#{e.class}: #{e.message}")
      end

      private

      attr_reader :setting

      def saml_settings(callback_url)
        settings = OneLogin::RubySaml::Settings.new
        settings.assertion_consumer_service_url = callback_url
        settings.issuer = setting.saml_sp_entity_id
        settings.idp_sso_target_url = setting.saml_idp_sso_url
        settings.idp_cert = setting.saml_idp_cert
        settings.name_identifier_format = "urn:oasis:names:tc:SAML:1.1:nameid-format:emailAddress"
        settings
      end
    end
  end
end
