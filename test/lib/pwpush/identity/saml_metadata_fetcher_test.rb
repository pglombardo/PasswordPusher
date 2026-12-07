# frozen_string_literal: true

require "test_helper"

class Pwpush::Identity::SamlMetadataFetcherTest < ActiveSupport::TestCase
  # A trimmed-down but realistic IdP metadata document (the shape Authentik/Keycloak/Okta all
  # produce), used to exercise the REXML parsing directly -- without going over the network,
  # which this test suite has no stubbing gem (webmock/vcr) to fake safely.
  METADATA_XML = <<~XML
    <?xml version="1.0"?>
    <md:EntityDescriptor xmlns:md="urn:oasis:names:tc:SAML:2.0:metadata" entityID="https://idp.example.org">
      <md:IDPSSODescriptor protocolSupportEnumeration="urn:oasis:names:tc:SAML:2.0:protocol">
        <md:KeyDescriptor use="signing">
          <ds:KeyInfo xmlns:ds="http://www.w3.org/2000/09/xmldsig#">
            <ds:X509Data>
              <ds:X509Certificate>MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEA</ds:X509Certificate>
            </ds:X509Data>
          </ds:KeyInfo>
        </md:KeyDescriptor>
        <md:SingleSignOnService Binding="urn:oasis:names:tc:SAML:2.0:bindings:HTTP-POST" Location="https://idp.example.org/sso/post"/>
        <md:SingleSignOnService Binding="urn:oasis:names:tc:SAML:2.0:bindings:HTTP-Redirect" Location="https://idp.example.org/sso/redirect"/>
      </md:IDPSSODescriptor>
    </md:EntityDescriptor>
  XML

  test "fetch fails immediately with no network call when no URL is configured" do
    result = Pwpush::Identity::SamlMetadataFetcher.fetch(nil)

    assert_not result.success?
    assert_match(/no metadata URL/, result.error)
  end

  test "parses the HTTP-Redirect SSO URL and certificate out of realistic metadata XML, ignoring HTTP-POST" do
    fetcher = Pwpush::Identity::SamlMetadataFetcher.new("https://idp.example.org/metadata")

    result = fetcher.send(:parse, METADATA_XML)

    assert result.success?
    assert_equal "https://idp.example.org/sso/redirect", result.sso_url
    assert_match(/\A-----BEGIN CERTIFICATE-----\nMIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEA\n-----END CERTIFICATE-----\n\z/, result.certificate)
  end

  test "fails with a clear error when there is no HTTP-Redirect binding" do
    xml = METADATA_XML.sub(
      '<md:SingleSignOnService Binding="urn:oasis:names:tc:SAML:2.0:bindings:HTTP-Redirect" Location="https://idp.example.org/sso/redirect"/>',
      ""
    )
    fetcher = Pwpush::Identity::SamlMetadataFetcher.new("https://idp.example.org/metadata")

    result = fetcher.send(:parse, xml)

    assert_not result.success?
    assert_match(/no HTTP-Redirect/, result.error)
  end

  test "fails with a clear error when there is no signing certificate" do
    xml = METADATA_XML.sub(/<ds:X509Certificate>.*<\/ds:X509Certificate>/, "")
    fetcher = Pwpush::Identity::SamlMetadataFetcher.new("https://idp.example.org/metadata")

    result = fetcher.send(:parse, xml)

    assert_not result.success?
    assert_match(/no signing certificate/, result.error)
  end

  test "fails with a clear error on malformed XML instead of raising" do
    fetcher = Pwpush::Identity::SamlMetadataFetcher.new("https://idp.example.org/metadata")

    result = fetcher.send(:parse, "<not><valid xml")

    assert_not result.success?
  end
end
