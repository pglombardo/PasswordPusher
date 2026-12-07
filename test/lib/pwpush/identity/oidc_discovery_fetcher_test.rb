# frozen_string_literal: true

require "test_helper"

class Pwpush::Identity::OidcDiscoveryFetcherTest < ActiveSupport::TestCase
  ISSUER = "https://idp.example.org/application/o/pwpush"

  DISCOVERY_JSON = {
    issuer: ISSUER,
    authorization_endpoint: "https://idp.example.org/application/o/authorize/",
    token_endpoint: "https://idp.example.org/application/o/token/",
    jwks_uri: "https://idp.example.org/application/o/pwpush/jwks/"
  }.to_json

  test "fetch fails immediately with no network call when no issuer is configured" do
    result = Pwpush::Identity::OidcDiscoveryFetcher.fetch(nil)

    assert_not result.success?
    assert_match(/no issuer/, result.error)
  end

  test "parses the three endpoints out of a realistic discovery document" do
    fetcher = Pwpush::Identity::OidcDiscoveryFetcher.new(ISSUER)

    result = fetcher.send(:parse, DISCOVERY_JSON)

    assert result.success?
    assert_equal "https://idp.example.org/application/o/authorize/", result.authorization_endpoint
    assert_equal "https://idp.example.org/application/o/token/", result.token_endpoint
    assert_equal "https://idp.example.org/application/o/pwpush/jwks/", result.jwks_uri
  end

  # Required by the OIDC spec itself, not an extra precaution: a discovery document whose own
  # `issuer` claim doesn't match the configured issuer could be a mix-up attack pointing the
  # client at a different authorization server's endpoints.
  test "fails with a clear error when the discovery document's issuer doesn't match the configured one" do
    xml = DISCOVERY_JSON.sub(ISSUER, "https://attacker.example.net")
    fetcher = Pwpush::Identity::OidcDiscoveryFetcher.new(ISSUER)

    result = fetcher.send(:parse, xml)

    assert_not result.success?
    assert_match(/issuer mismatch/, result.error)
  end

  test "fails with a clear error when a required endpoint is missing" do
    json = JSON.parse(DISCOVERY_JSON)
    json.delete("jwks_uri")
    fetcher = Pwpush::Identity::OidcDiscoveryFetcher.new(ISSUER)

    result = fetcher.send(:parse, json.to_json)

    assert_not result.success?
    assert_match(/jwks_uri/, result.error)
  end

  test "fails with a clear error on malformed JSON instead of raising" do
    fetcher = Pwpush::Identity::OidcDiscoveryFetcher.new(ISSUER)

    result = fetcher.send(:parse, "{not valid json")

    assert_not result.success?
  end

  test "follows a redirect from the issuer's discovery URL" do
    redirect = Net::HTTPFound.new("1.1", "302", "Found")
    redirect["location"] = "https://idp.example.org/.well-known/openid-configuration"

    success = Net::HTTPOK.new("1.1", "200", "OK")
    success.instance_variable_set(:@read, true)
    success.instance_variable_set(:@body, DISCOVERY_JSON)

    responses = [redirect, success]
    fake_http = Object.new
    fake_http.define_singleton_method(:get) { |*| responses.shift }

    Net::HTTP.stub(:start, ->(*args, **kwargs, &blk) { blk.call(fake_http) }) do
      result = Pwpush::Identity::OidcDiscoveryFetcher.fetch(ISSUER)

      assert result.success?
      assert_equal "https://idp.example.org/application/o/token/", result.token_endpoint
    end
  end

  test "gives up after too many redirects instead of looping forever" do
    redirect = Net::HTTPFound.new("1.1", "302", "Found")
    redirect["location"] = "#{ISSUER}/.well-known/openid-configuration"

    fake_http = Object.new
    fake_http.define_singleton_method(:get) { |*| redirect }

    Net::HTTP.stub(:start, ->(*args, **kwargs, &blk) { blk.call(fake_http) }) do
      result = Pwpush::Identity::OidcDiscoveryFetcher.fetch(ISSUER)

      assert_not result.success?
      assert_match(/too many redirects/, result.error)
    end
  end
end
