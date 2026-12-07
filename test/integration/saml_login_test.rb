# frozen_string_literal: true

require "test_helper"

begin
  require "onelogin/ruby-saml"
  PWPUSH_SAML_LOGIN_TEST_GEM_AVAILABLE = true
rescue LoadError
  PWPUSH_SAML_LOGIN_TEST_GEM_AVAILABLE = false
end

class SamlLoginTest < ActionDispatch::IntegrationTest
  teardown do
    Settings.reload!
  end

  test "both SAML endpoints 404 when SAML is not ready (not enabled / metadata never fetched)" do
    get user_saml_session_path
    assert_response :not_found

    post user_saml_session_callback_path, params: {SAMLResponse: "whatever"}
    assert_response :not_found
  end

  test "the login page shows the SSO button only once SAML is fully ready" do
    get new_user_session_path
    assert_select "a", text: "Sign in with SSO", count: 0

    AuthenticationSetting.current.update!(
      saml_enabled: true,
      saml_idp_metadata_url: "https://idp.example.org/metadata",
      saml_sp_entity_id: "https://pushes.example.org"
    )
    get new_user_session_path
    assert_select "a", text: "Sign in with SSO", count: 0 # enabled but metadata never fetched

    AuthenticationSetting.current.update!(saml_idp_sso_url: "https://idp.example.org/sso", saml_idp_cert: "fake-cert")
    get new_user_session_path
    assert_select "a", text: "Sign in with SSO"
  end

  test "GET /users/auth/saml fails gracefully without the ruby-saml gem, redirecting back with an alert" do
    skip "ruby-saml gem is installed; this test only covers the no-gem fallback path" if PWPUSH_SAML_LOGIN_TEST_GEM_AVAILABLE
    make_saml_ready!

    get user_saml_session_path
    assert_response :redirect
    assert_equal "SAML login is not available right now.", flash[:alert]
  end

  test "the callback fails gracefully without the ruby-saml gem, and logs a login_failure event" do
    skip "ruby-saml gem is installed; this test only covers the no-gem fallback path" if PWPUSH_SAML_LOGIN_TEST_GEM_AVAILABLE
    make_saml_ready!

    assert_no_difference -> { User.count } do
      assert_difference -> { AuthenticationEvent.where(event: "login_failure").count }, 1 do
        post user_saml_session_callback_path, params: {SAMLResponse: "whatever"}
      end
    end

    assert_response :redirect
    assert_equal "SAML sign-in failed.", flash[:alert]
  end

  test "disable_logins blocks SAML login even when SAML is ready" do
    make_saml_ready!
    Settings.disable_logins = true

    get user_saml_session_path
    assert_response :not_found
  end

  private

  def make_saml_ready!
    AuthenticationSetting.current.update!(
      saml_enabled: true,
      saml_idp_metadata_url: "https://idp.example.org/metadata",
      saml_sp_entity_id: "https://pushes.example.org",
      saml_idp_sso_url: "https://idp.example.org/sso",
      saml_idp_cert: "fake-cert"
    )
  end
end
