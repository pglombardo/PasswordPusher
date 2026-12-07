# frozen_string_literal: true

require "test_helper"

begin
  require "jwt"
  PWPUSH_JWT_GEM_AVAILABLE = true
rescue LoadError
  PWPUSH_JWT_GEM_AVAILABLE = false
end

# Unlike SAML (where building a real signed fixture needs ruby-saml's own XMLSecurity signing
# plumbing), a real signed OIDC ID token is simple enough -- one RSA keypair, one JWT.encode
# call -- to build directly in this test file with the real `jwt` gem, no stubbing of the
# signature-verification path at all. Only the two network calls (token endpoint, JWKS endpoint)
# are stubbed, same Net::HTTP.stub technique as SamlMetadataFetcherTest/OidcDiscoveryFetcherTest.
class Pwpush::Identity::OidcAuthenticatorTest < ActiveSupport::TestCase
  setup do
    skip "jwt gem is not installed" unless PWPUSH_JWT_GEM_AVAILABLE

    @rsa_key = OpenSSL::PKey::RSA.generate(2048)
    @jwk = JWT::JWK.new(@rsa_key, {kid: "test-key-1"})

    @setting = AuthenticationSetting.current
    @setting.update!(
      oidc_enabled: true,
      oidc_issuer: "https://idp.example.org/application/o/pwpush",
      oidc_client_id: "pwpush-client",
      oidc_client_secret: "pwpush-secret",
      oidc_authorization_endpoint: "https://idp.example.org/application/o/authorize/",
      oidc_token_endpoint: "https://idp.example.org/application/o/token/",
      oidc_jwks_uri: "https://idp.example.org/application/o/pwpush/jwks/"
    )
  end

  def jwks_json
    {keys: [@jwk.export]}.to_json
  end

  def id_token_for(claims)
    default_claims = {
      iss: @setting.oidc_issuer,
      aud: @setting.oidc_client_id,
      sub: "user-123",
      exp: 5.minutes.from_now.to_i,
      iat: Time.now.to_i
    }
    JWT.encode(default_claims.merge(claims), @rsa_key, "RS256", {kid: @jwk.kid})
  end

  def stub_network(token_response_body:, &block)
    token_response = Net::HTTPOK.new("1.1", "200", "OK")
    token_response.instance_variable_set(:@read, true)
    token_response.instance_variable_set(:@body, token_response_body)

    jwks_response = Net::HTTPOK.new("1.1", "200", "OK")
    jwks_response.instance_variable_set(:@read, true)
    jwks_response.instance_variable_set(:@body, jwks_json)

    fake_http = Object.new
    fake_http.define_singleton_method(:post) { |*| token_response }
    fake_http.define_singleton_method(:get) { |*| jwks_response }

    Net::HTTP.stub(:start, ->(*args, **kwargs, &blk) { blk.call(fake_http) }, &block)
  end

  test "authentication_request_url builds a real authorization URL with state and nonce" do
    auth = Pwpush::Identity::OidcAuthenticator.new(@setting)

    authn_request = auth.authentication_request_url("https://pushes.example.org/users/auth/oidc/callback")

    assert authn_request.state.present?
    assert authn_request.nonce.present?
    assert_match %r{\Ahttps://idp\.example\.org/application/o/authorize/\?}, authn_request.url
    params = CGI.parse(URI.parse(authn_request.url).query)
    assert_equal ["code"], params["response_type"]
    assert_equal ["pwpush-client"], params["client_id"]
    assert_equal [authn_request.state], params["state"]
    assert_equal [authn_request.nonce], params["nonce"]
  end

  test "authentication_request_url returns nil when OIDC isn't ready" do
    @setting.update!(oidc_jwks_uri: nil)
    auth = Pwpush::Identity::OidcAuthenticator.new(@setting)

    assert_nil auth.authentication_request_url("https://pushes.example.org/users/auth/oidc/callback")
  end

  test "process_callback accepts a real, validly signed ID token end to end" do
    auth = Pwpush::Identity::OidcAuthenticator.new(@setting)
    id_token = id_token_for(email: "user@example.org", groups: ["team-a"], nonce: "the-nonce")
    token_body = {id_token: id_token}.to_json

    result = stub_network(token_response_body: token_body) do
      auth.process_callback(
        "the-code", "https://pushes.example.org/users/auth/oidc/callback",
        actual_state: "the-state", expected_state: "the-state", expected_nonce: "the-nonce"
      )
    end

    assert result.success?
    assert_equal "user-123", result.uid
    assert_equal "user@example.org", result.email
    assert_equal ["team-a"], result.groups
  end

  test "process_callback fails closed on a state mismatch, without even calling the token endpoint" do
    auth = Pwpush::Identity::OidcAuthenticator.new(@setting)

    Net::HTTP.stub(:start, ->(*) { raise "should not reach the network" }) do
      result = auth.process_callback(
        "the-code", "https://pushes.example.org/users/auth/oidc/callback",
        actual_state: "attacker-supplied-state", expected_state: "the-real-state", expected_nonce: "the-nonce"
      )

      assert_not result.success?
      assert_match(/state mismatch/, result.error)
    end
  end

  test "process_callback fails closed when expected_state is blank (session lost it)" do
    auth = Pwpush::Identity::OidcAuthenticator.new(@setting)

    Net::HTTP.stub(:start, ->(*) { raise "should not reach the network" }) do
      result = auth.process_callback(
        "the-code", "https://pushes.example.org/users/auth/oidc/callback",
        actual_state: "whatever", expected_state: nil, expected_nonce: "the-nonce"
      )

      assert_not result.success?
      assert_match(/state mismatch/, result.error)
    end
  end

  test "process_callback rejects an ID token whose nonce doesn't match (replay)" do
    auth = Pwpush::Identity::OidcAuthenticator.new(@setting)
    id_token = id_token_for(email: "user@example.org", nonce: "a-captured-nonce")
    token_body = {id_token: id_token}.to_json

    result = stub_network(token_response_body: token_body) do
      auth.process_callback(
        "the-code", "https://pushes.example.org/users/auth/oidc/callback",
        actual_state: "the-state", expected_state: "the-state", expected_nonce: "the-expected-nonce"
      )
    end

    assert_not result.success?
    assert_match(/nonce mismatch/, result.error)
  end

  test "process_callback rejects an ID token signed by a key not in the IdP's JWKS" do
    auth = Pwpush::Identity::OidcAuthenticator.new(@setting)
    other_key = OpenSSL::PKey::RSA.generate(2048)
    forged_token = JWT.encode(
      {iss: @setting.oidc_issuer, aud: @setting.oidc_client_id, sub: "attacker", exp: 5.minutes.from_now.to_i, email: "attacker@example.org", nonce: "the-nonce"},
      other_key, "RS256", {kid: @jwk.kid}
    )
    token_body = {id_token: forged_token}.to_json

    result = stub_network(token_response_body: token_body) do
      auth.process_callback(
        "the-code", "https://pushes.example.org/users/auth/oidc/callback",
        actual_state: "the-state", expected_state: "the-state", expected_nonce: "the-nonce"
      )
    end

    assert_not result.success?
    assert_match(/invalid ID token/, result.error)
  end

  test "process_callback rejects an ID token issued to a different audience" do
    auth = Pwpush::Identity::OidcAuthenticator.new(@setting)
    id_token = id_token_for(aud: "a-different-client", email: "user@example.org", nonce: "the-nonce")
    token_body = {id_token: id_token}.to_json

    result = stub_network(token_response_body: token_body) do
      auth.process_callback(
        "the-code", "https://pushes.example.org/users/auth/oidc/callback",
        actual_state: "the-state", expected_state: "the-state", expected_nonce: "the-nonce"
      )
    end

    assert_not result.success?
    assert_match(/invalid ID token/, result.error)
  end

  test "process_callback rejects an expired ID token" do
    auth = Pwpush::Identity::OidcAuthenticator.new(@setting)
    id_token = id_token_for(exp: 5.minutes.ago.to_i, email: "user@example.org", nonce: "the-nonce")
    token_body = {id_token: id_token}.to_json

    result = stub_network(token_response_body: token_body) do
      auth.process_callback(
        "the-code", "https://pushes.example.org/users/auth/oidc/callback",
        actual_state: "the-state", expected_state: "the-state", expected_nonce: "the-nonce"
      )
    end

    assert_not result.success?
    assert_match(/invalid ID token/, result.error)
  end

  test "process_callback fails with a clear message when the token endpoint has no id_token" do
    auth = Pwpush::Identity::OidcAuthenticator.new(@setting)

    result = stub_network(token_response_body: {access_token: "whatever"}.to_json) do
      auth.process_callback(
        "the-code", "https://pushes.example.org/users/auth/oidc/callback",
        actual_state: "the-state", expected_state: "the-state", expected_nonce: "the-nonce"
      )
    end

    assert_not result.success?
    assert_match(/no id_token/, result.error)
  end
end
