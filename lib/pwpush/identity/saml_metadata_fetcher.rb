# frozen_string_literal: true

require "net/http"
require "uri"
require "rexml/document"

module Pwpush
  module Identity
    # Fetches and parses an IdP's SAML metadata XML into the SSO redirect URL + signing
    # certificate AuthenticationSetting needs (saml_idp_sso_url/saml_idp_cert), per SPEC-0001
    # §4.5 point 3. Triggered by an admin action ("Fetch IdP metadata" in /admin/authentication),
    # not a periodic job -- see the Fase 3 scope note in docs/specs/0001-ldap-saml-sso-rbac.md.
    #
    # Uses only Ruby/Rails stdlib (Net::HTTP, REXML, already a transitive Gemfile.lock dependency
    # via other gems -- confirmed present, unlike net-ldap/ruby-saml) so, unlike the other
    # Identity classes, this one has no gem-missing fallback path to worry about.
    #
    # REXML's XPath here matches by local-name() rather than a literal "md:SingleSignOnService"
    # tag, since different IdPs serve their metadata with different namespace prefixes (md:,
    # saml2:, or none) for the same elements.
    class SamlMetadataFetcher
      SSO_REDIRECT_BINDING = "urn:oasis:names:tc:SAML:2.0:bindings:HTTP-Redirect"
      MAX_REDIRECTS = 5

      Result = Struct.new(:success?, :sso_url, :slo_url, :certificate, :error, keyword_init: true) do
        def self.failure(error)
          new(success?: false, error: error)
        end

        def self.success(sso_url:, slo_url:, certificate:)
          new(success?: true, sso_url: sso_url, slo_url: slo_url, certificate: certificate)
        end
      end

      def self.fetch(url)
        new(url).fetch
      end

      def initialize(url)
        @url = url
      end

      def fetch
        return Result.failure("no metadata URL configured") if url.blank?

        parse(http_get(url))
      rescue => e
        Result.failure("#{e.class}: #{e.message}")
      end

      private

      attr_reader :url

      # Follows redirects: confirmed necessary against a real IdP -- Authentik's own "friendly"
      # metadata URL (the one its UI shows you to copy) 302s to an /api/v3/... endpoint.
      def http_get(url, redirects_remaining = MAX_REDIRECTS)
        uri = URI.parse(url)
        raise "metadata URL must be http or https" unless %w[http https].include?(uri.scheme)

        response = Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https", open_timeout: 5, read_timeout: 10) do |http|
          http.get(uri)
        end

        case response
        when Net::HTTPSuccess
          response.body
        when Net::HTTPRedirection
          raise "too many redirects fetching metadata" if redirects_remaining <= 0
          http_get(URI.join(url, response["location"]).to_s, redirects_remaining - 1)
        else
          raise "HTTP #{response.code} fetching metadata"
        end
      end

      def parse(xml)
        document = REXML::Document.new(xml)

        sso_url = REXML::XPath.first(
          document,
          "//*[local-name()='SingleSignOnService'][@Binding='#{SSO_REDIRECT_BINDING}']/@Location"
        )&.value
        return Result.failure("no HTTP-Redirect SingleSignOnService found in metadata") if sso_url.blank?

        raw_cert = REXML::XPath.first(document, "//*[local-name()='X509Certificate']")&.text
        return Result.failure("no signing certificate found in metadata") if raw_cert.blank?

        # Fase 5 (SLO): optional -- not every IdP advertises a SingleLogoutService, and SAML login
        # keeps working without one (see AuthenticationSetting#saml_slo_ready? /
        # SamlAuthenticator#logout_request_url, both nil-tolerant on this).
        slo_url = REXML::XPath.first(
          document,
          "//*[local-name()='SingleLogoutService'][@Binding='#{SSO_REDIRECT_BINDING}']/@Location"
        )&.value

        Result.success(sso_url: sso_url, slo_url: slo_url, certificate: to_pem(raw_cert))
      rescue REXML::ParseException => e
        Result.failure("invalid XML: #{e.message}")
      end

      def to_pem(raw_cert)
        base64 = raw_cert.strip.gsub(/\s+/, "")
        "-----BEGIN CERTIFICATE-----\n#{base64.scan(/.{1,64}/).join("\n")}\n-----END CERTIFICATE-----\n"
      end
    end
  end
end
