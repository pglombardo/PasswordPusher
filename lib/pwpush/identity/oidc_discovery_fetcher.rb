# frozen_string_literal: true

require "net/http"
require "uri"
require "json"

module Pwpush
  module Identity
    # Fetches and parses an OIDC issuer's discovery document (the standard
    # `{issuer}/.well-known/openid-configuration` endpoint every real OIDC provider serves) into
    # the three endpoint URLs AuthenticationSetting needs (oidc_authorization_endpoint/
    # oidc_token_endpoint/oidc_jwks_uri), per SPEC-0001 Fase 5. Triggered by an admin action
    # ("Fetch OIDC discovery document" in /admin/authentication), same shape as
    # SamlMetadataFetcher/"Fetch IdP metadata".
    #
    # Uses only Ruby/Rails stdlib (Net::HTTP, JSON), same reasoning as SamlMetadataFetcher.
    class OidcDiscoveryFetcher
      MAX_REDIRECTS = 5

      Result = Struct.new(:success?, :authorization_endpoint, :token_endpoint, :jwks_uri, :error, keyword_init: true) do
        def self.failure(error)
          new(success?: false, error: error)
        end

        def self.success(authorization_endpoint:, token_endpoint:, jwks_uri:)
          new(success?: true, authorization_endpoint: authorization_endpoint, token_endpoint: token_endpoint, jwks_uri: jwks_uri)
        end
      end

      def self.fetch(issuer)
        new(issuer).fetch
      end

      def initialize(issuer)
        @issuer = issuer
      end

      def fetch
        return Result.failure("no issuer configured") if issuer.blank?

        parse(http_get(discovery_url))
      rescue => e
        Result.failure("#{e.class}: #{e.message}")
      end

      private

      attr_reader :issuer

      def discovery_url
        "#{issuer.chomp("/")}/.well-known/openid-configuration"
      end

      # Same redirect-following reasoning as SamlMetadataFetcher#http_get.
      def http_get(url, redirects_remaining = MAX_REDIRECTS)
        uri = URI.parse(url)
        raise "issuer must be http or https" unless %w[http https].include?(uri.scheme)

        response = Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https", open_timeout: 5, read_timeout: 10) do |http|
          http.get(uri)
        end

        case response
        when Net::HTTPSuccess
          response.body
        when Net::HTTPRedirection
          raise "too many redirects fetching discovery document" if redirects_remaining <= 0
          http_get(URI.join(url, response["location"]).to_s, redirects_remaining - 1)
        else
          raise "HTTP #{response.code} fetching discovery document"
        end
      end

      def parse(json)
        data = JSON.parse(json)

        # Required by the OIDC spec itself (not an extra precaution this class invented): the
        # discovery document's own `issuer` claim MUST exactly match the issuer URL it was
        # fetched from, or a mix-up attack could point a client at a different, attacker-chosen
        # authorization server's endpoints while keeping the configured issuer string unchanged.
        unless data["issuer"] == issuer
          return Result.failure("issuer mismatch: configured #{issuer.inspect}, discovery document says #{data["issuer"].inspect}")
        end

        %w[authorization_endpoint token_endpoint jwks_uri].each do |key|
          return Result.failure("discovery document has no #{key}") if data[key].blank?
        end

        Result.success(
          authorization_endpoint: data["authorization_endpoint"],
          token_endpoint: data["token_endpoint"],
          jwks_uri: data["jwks_uri"]
        )
      rescue JSON::ParserError => e
        Result.failure("invalid JSON: #{e.message}")
      end
    end
  end
end
