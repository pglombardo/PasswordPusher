# frozen_string_literal: true

require "test_helper"

begin
  require "jwt"
  PWPUSH_OIDC_LOGIN_TEST_GEM_AVAILABLE = true
rescue LoadError
  PWPUSH_OIDC_LOGIN_TEST_GEM_AVAILABLE = false
end

class OidcLoginTest < ActionDispatch::IntegrationTest
  teardown do
    Settings.reload!
  end

  test "both OIDC endpoints 404 when OIDC is not ready" do
    get user_oidc_session_path
    assert_response :not_found

    get user_oidc_session_callback_path, params: {code: "whatever", state: "whatever"}
    assert_response :not_found
  end

  test "the login page shows the OIDC button only once OIDC is fully ready" do
    get new_user_session_path
    assert_select "a", text: "Sign in with OIDC", count: 0

    make_oidc_ready!(jwks_uri: nil)
    get new_user_session_path
    assert_select "a", text: "Sign in with OIDC", count: 0 # enabled but discovery never fetched

    AuthenticationSetting.current.update!(oidc_jwks_uri: "https://idp.example.org/jwks")
    get new_user_session_path
    assert_select "a", text: "Sign in with OIDC"
  end

  test "GET /users/auth/oidc redirects to the authorization endpoint and stashes state+nonce" do
    skip "jwt gem is not installed" unless PWPUSH_OIDC_LOGIN_TEST_GEM_AVAILABLE
    make_oidc_ready!

    get user_oidc_session_path

    assert_response :redirect
    assert_match %r{\Ahttps://idp\.example\.org/authorize}, response.location
    assert session[:oidc_state].present?
    assert session[:oidc_nonce].present?
  end

  test "the callback fails gracefully without the jwt gem, and logs a login_failure event" do
    skip "jwt gem is installed; this test only covers the no-gem fallback path" if PWPUSH_OIDC_LOGIN_TEST_GEM_AVAILABLE
    make_oidc_ready!

    assert_no_difference -> { User.count } do
      assert_difference -> { AuthenticationEvent.where(event: "login_failure").count }, 1 do
        get user_oidc_session_callback_path, params: {code: "whatever", state: "whatever"}
      end
    end

    assert_response :redirect
    assert_equal "OIDC sign-in failed.", flash[:alert]
  end

  test "a full real sign-in: authorization redirect, then a real signed ID token at the callback, provisions a new user" do
    skip "jwt gem is not installed" unless PWPUSH_OIDC_LOGIN_TEST_GEM_AVAILABLE
    make_oidc_ready!

    get user_oidc_session_path
    state = session[:oidc_state]
    nonce = session[:oidc_nonce]
    assert state.present?

    id_token = build_id_token(email: "newuser@example.org", nonce: nonce)

    stub_token_and_jwks(id_token: id_token) do
      assert_difference -> { User.count }, 1 do
        get user_oidc_session_callback_path, params: {code: "the-code", state: state}
      end
    end

    assert_response :redirect
    assert_equal "newuser@example.org", User.last.email
    assert @controller.current_user.present?
  end

  test "disable_logins blocks OIDC login even when OIDC is ready" do
    make_oidc_ready!
    Settings.disable_logins = true

    get user_oidc_session_path
    assert_response :not_found
  end

  private

  def make_oidc_ready!(jwks_uri: "https://idp.example.org/jwks")
    AuthenticationSetting.current.update!(
      oidc_enabled: true,
      oidc_issuer: "https://idp.example.org",
      oidc_client_id: "pwpush-client",
      oidc_client_secret: "pwpush-secret",
      oidc_authorization_endpoint: "https://idp.example.org/authorize",
      oidc_token_endpoint: "https://idp.example.org/token",
      oidc_jwks_uri: jwks_uri
    )
  end

  def build_id_token(email:, nonce:)
    @rsa_key ||= OpenSSL::PKey::RSA.generate(2048)
    jwk = JWT::JWK.new(@rsa_key, {kid: "test-key"})
    claims = {
      iss: "https://idp.example.org",
      aud: "pwpush-client",
      sub: "sub-#{SecureRandom.hex(4)}",
      exp: 5.minutes.from_now.to_i,
      email: email,
      nonce: nonce
    }
    @jwks_json = {keys: [jwk.export]}.to_json
    JWT.encode(claims, @rsa_key, "RS256", {kid: jwk.kid})
  end

  def stub_token_and_jwks(id_token:, &block)
    token_response = Net::HTTPOK.new("1.1", "200", "OK")
    token_response.instance_variable_set(:@read, true)
    token_response.instance_variable_set(:@body, {id_token: id_token}.to_json)

    jwks_response = Net::HTTPOK.new("1.1", "200", "OK")
    jwks_response.instance_variable_set(:@read, true)
    jwks_response.instance_variable_set(:@body, @jwks_json)

    fake_http = Object.new
    fake_http.define_singleton_method(:post) { |*| token_response }
    fake_http.define_singleton_method(:get) { |*| jwks_response }

    Net::HTTP.stub(:start, ->(*args, **kwargs, &blk) { blk.call(fake_http) }, &block)
  end
end
