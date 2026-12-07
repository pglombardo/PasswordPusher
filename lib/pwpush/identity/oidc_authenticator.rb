# frozen_string_literal: true

require "net/http"
require "uri"
require "json"
require "securerandom"

module Pwpush
  module Identity
    # Generic OIDC login (Authorization Code flow), per SPEC-0001 Fase 5. Reuses the same
    # JitProvisioner every other identity source feeds, via a Result shaped exactly like
    # LdapAuthenticator/SamlAuthenticator's.
    #
    # Hand-rolled against the real `jwt` gem (ID token signature verification via JWKS) and
    # Ruby/Rails stdlib (Net::HTTP for the authorization-code-for-tokens exchange and JWKS
    # fetch), not `omniauth`/`omniauth-oauth2`/`omniauth_openid_connect` -- same "lazy-required,
    # never loaded at boot" reasoning as SamlAuthenticator's header comment: a gem that must
    # already be loaded when `devise(*modules)` runs would crash every page, not just OIDC
    # login, if it's ever missing. jwt is an explicit Gemfile dependency (unlike net-ldap/
    # ruby-saml at the time they were first written, it's added alongside this file), but kept
    # lazy-required anyway for the same fails-closed property if a future deploy somehow omits it.
    class OidcAuthenticator
      Result = Struct.new(:success?, :uid, :email, :groups, :raw_info, :error, keyword_init: true) do
        def self.failure(error)
          new(success?: false, error: error)
        end

        def self.success(uid:, email:, groups:, raw_info:)
          new(success?: true, uid: uid, email: email, groups: groups, raw_info: raw_info)
        end
      end

      # state: CSRF protection -- the caller stashes it in the session and passes it back as
      # expected_state on #process_callback, which fails closed on any mismatch (no
      # ruby-saml-style "skip the check if nil" escape hatch here: unlike SAML, there is no
      # IdP-initiated OIDC flow to accommodate, so state is always required).
      # nonce: replay protection for the ID token itself -- carried through the IdP and asserted
      # back inside the signed ID token's own "nonce" claim, so it can't be stripped in transit.
      AuthorizationRequestUrl = Struct.new(:url, :state, :nonce, keyword_init: true)

      JWKS_CACHE_PREFIX = "pwpush:oidc-jwks:"
      JWKS_CACHE_TTL = 1.hour

      def initialize(setting)
        @setting = setting
      end

      def authentication_request_url(callback_url)
        require "jwt"
        return nil unless setting.oidc_ready?

        state = SecureRandom.hex(16)
        nonce = SecureRandom.hex(16)
        query = URI.encode_www_form(
          response_type: "code",
          client_id: setting.oidc_client_id,
          redirect_uri: callback_url,
          scope: "openid email profile",
          state: state,
          nonce: nonce
        )

        AuthorizationRequestUrl.new(url: "#{setting.oidc_authorization_endpoint}?#{query}", state: state, nonce: nonce)
      rescue LoadError
        nil
      end

      # expected_state/actual_state: see AuthorizationRequestUrl's comment -- a mismatch (or a
      # missing expected_state, meaning the session lost it, e.g. it expired) always fails here,
      # deliberately with no nil-skips-the-check path.
      def process_callback(code, callback_url, actual_state:, expected_state:, expected_nonce:)
        require "jwt"

        return Result.failure("missing authorization code") if code.blank?
        return Result.failure("state mismatch (possible CSRF)") if expected_state.blank? || actual_state != expected_state

        tokens = exchange_code_for_tokens(code, callback_url)
        return Result.failure(tokens.error) unless tokens.success?

        claims = verify_id_token(tokens.id_token, expected_nonce: expected_nonce)
        return Result.failure(claims.error) unless claims.success?

        payload = claims.payload
        email = payload[setting.oidc_attribute_email]
        return Result.failure("ID token has no #{setting.oidc_attribute_email} claim") if email.blank?

        groups = Array(payload[setting.oidc_attribute_groups])

        Result.success(uid: payload["sub"], email: email, groups: groups, raw_info: payload)
      rescue LoadError
        Result.failure("the jwt gem is not installed (run `bundle add jwt`)")
      rescue => e
        Result.failure("#{e.class}: #{e.message}")
      end

      private

      attr_reader :setting

      TokenResponse = Struct.new(:success?, :id_token, :error, keyword_init: true) do
        def self.failure(error)
          new(success?: false, error: error)
        end

        def self.success(id_token:)
          new(success?: true, id_token: id_token)
        end
      end

      def exchange_code_for_tokens(code, callback_url)
        uri = URI.parse(setting.oidc_token_endpoint)
        body = URI.encode_www_form(
          grant_type: "authorization_code",
          code: code,
          redirect_uri: callback_url,
          client_id: setting.oidc_client_id,
          client_secret: setting.oidc_client_secret
        )

        response = Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https", open_timeout: 5, read_timeout: 10) do |http|
          http.post(uri.request_uri, body, {"Content-Type" => "application/x-www-form-urlencoded"})
        end

        return TokenResponse.failure("HTTP #{response.code} from token endpoint") unless response.is_a?(Net::HTTPSuccess)

        data = JSON.parse(response.body)
        return TokenResponse.failure("token endpoint response has no id_token") if data["id_token"].blank?

        TokenResponse.success(id_token: data["id_token"])
      rescue => e
        TokenResponse.failure("#{e.class}: #{e.message}")
      end

      ClaimsResult = Struct.new(:success?, :payload, :error, keyword_init: true) do
        def self.failure(error)
          new(success?: false, error: error)
        end

        def self.success(payload:)
          new(success?: true, payload: payload)
        end
      end

      def verify_id_token(id_token, expected_nonce:)
        payload, _header = JWT.decode(
          id_token, nil, true,
          algorithms: ["RS256"],
          jwks: fetch_jwks,
          iss: setting.oidc_issuer, verify_iss: true,
          aud: setting.oidc_client_id, verify_aud: true,
          verify_expiration: true
        )

        # "nonce" is an OIDC convention, not a jwt-gem-verified JWT claim -- checked by hand,
        # against the signed payload (so it can't be altered in transit, only stripped --
        # dropping it entirely would make this comparison fail closed since expected_nonce is
        # never blank for a flow #authentication_request_url started).
        if expected_nonce.present? && payload["nonce"] != expected_nonce
          return ClaimsResult.failure("nonce mismatch (possible replay)")
        end

        ClaimsResult.success(payload: payload)
      rescue JWT::Error => e
        ClaimsResult.failure("invalid ID token: #{e.message}")
      end

      # Cached (ordinary key rotation is infrequent) rather than fetched on every login -- same
      # reasoning as SAML's IdP cert being admin-fetched-and-stored rather than re-fetched per
      # login, just automatic here instead of an admin action, since JWKS rotation is expected to
      # be routine and self-serve (unlike a SAML cert swap, which already needs an admin to
      # re-run "Fetch IdP metadata" regardless).
      def fetch_jwks
        raw = Rails.cache.fetch("#{JWKS_CACHE_PREFIX}#{setting.oidc_jwks_uri}", expires_in: JWKS_CACHE_TTL) { http_get_jwks }
        JWT::JWK::Set.new(JSON.parse(raw))
      end

      def http_get_jwks
        uri = URI.parse(setting.oidc_jwks_uri)
        Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https", open_timeout: 5, read_timeout: 10) do |http|
          http.get(uri.request_uri).body
        end
      end
    end
  end
end
