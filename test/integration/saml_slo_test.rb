# frozen_string_literal: true

require "test_helper"

begin
  require "onelogin/ruby-saml"
  PWPUSH_SAML_SLO_TEST_GEM_AVAILABLE = true
rescue LoadError
  PWPUSH_SAML_SLO_TEST_GEM_AVAILABLE = false
end

# Fase 5: SAML Single Logout (SLO), full stack. See
# test/lib/pwpush/identity/saml_authenticator_test.rb for why these can use the real ruby-saml
# classes end-to-end (no stubbing) despite not having a real signing key.
class SamlSloTest < ActionDispatch::IntegrationTest
  teardown do
    Settings.reload!
  end

  def make_saml_ready!(slo: true)
    AuthenticationSetting.current.update!(
      saml_enabled: true,
      saml_idp_metadata_url: "https://idp.example.org/metadata",
      saml_sp_entity_id: "https://pushes.example.org",
      saml_idp_sso_url: "https://idp.example.org/sso",
      saml_idp_slo_url: (slo ? "https://idp.example.org/slo" : nil),
      saml_idp_cert: "fake-cert"
    )
  end

  def sign_in_saml_user!(user, name_id: user.email)
    ExternalIdentity.find_or_create_by!(provider: "saml", uid: name_id) { |i| i.user = user }
    sign_in user
  end

  def saml_param_from(url, name)
    CGI.parse(URI.parse(url).query)[name].first
  end

  test "signing out a SAML user with SLO configured redirects to the IdP and clears the local session" do
    skip "ruby-saml gem is not installed" unless PWPUSH_SAML_SLO_TEST_GEM_AVAILABLE
    make_saml_ready!
    user = users(:luca)
    sign_in_saml_user!(user)

    assert_difference -> { AuthenticationEvent.where(event: "logout").count }, 1 do
      delete destroy_user_session_path
    end

    assert_response :see_other
    assert_match %r{\Ahttps://idp\.example\.org/slo}, response.location
    assert saml_param_from(response.location, "SAMLRequest").present?
    assert session[:saml_logout_request_id].present?
    assert_nil @controller.current_user
  end

  test "signing out a SAML user falls back to a plain local sign-out when SLO isn't configured" do
    make_saml_ready!(slo: false)
    user = users(:luca)
    sign_in_saml_user!(user)

    delete destroy_user_session_path

    assert_response :redirect
    assert_no_match %r{idp\.example\.org}, response.location
    assert_nil @controller.current_user
  end

  test "signing out a user who never authenticated via SAML is unaffected by SLO being configured" do
    make_saml_ready!
    user = users(:luca)
    sign_in user # no ExternalIdentity at all

    delete destroy_user_session_path

    assert_response :redirect
    assert_no_match %r{idp\.example\.org}, response.location
    assert_nil @controller.current_user
  end

  test "the SLO callback accepts a real LogoutResponse from the IdP and redirects to sign-in" do
    skip "ruby-saml gem is not installed" unless PWPUSH_SAML_SLO_TEST_GEM_AVAILABLE
    make_saml_ready!
    user = users(:luca)
    sign_in_saml_user!(user)
    delete destroy_user_session_path # kicks off SP-initiated SLO, stashes the request id
    request_id = session[:saml_logout_request_id]
    assert request_id.present?

    settings = Pwpush::Identity::SamlAuthenticator.new(AuthenticationSetting.current).send(
      :saml_settings, "https://pushes.example.org/users/auth/saml/slo/callback"
    )
    response_url = OneLogin::RubySaml::SloLogoutresponse.new.create(settings, request_id)

    get user_saml_slo_callback_path, params: {SAMLResponse: saml_param_from(response_url, "SAMLResponse")}

    assert_response :redirect
    assert_nil session[:saml_logout_request_id]
  end

  test "the SLO callback accepts a real IdP-initiated LogoutRequest, signs the browser out, and redirects back to the IdP" do
    skip "ruby-saml gem is not installed" unless PWPUSH_SAML_SLO_TEST_GEM_AVAILABLE
    make_saml_ready!
    user = users(:luca)
    sign_in_saml_user!(user, name_id: "luca@idp.example.org")

    settings = Pwpush::Identity::SamlAuthenticator.new(AuthenticationSetting.current).send(
      :saml_settings, "https://pushes.example.org/users/auth/saml/slo/callback", name_id: "luca@idp.example.org"
    )
    request_url = OneLogin::RubySaml::Logoutrequest.new.create(settings)

    assert_difference -> { AuthenticationEvent.where(event: "logout").count }, 1 do
      get user_saml_slo_callback_path, params: {SAMLRequest: saml_param_from(request_url, "SAMLRequest")}
    end

    assert_response :redirect
    assert_match %r{\Ahttps://idp\.example\.org/slo}, response.location
    assert_nil @controller.current_user
  end

  test "both SLO-affected endpoints 404 when SAML is not ready" do
    delete destroy_user_session_path # no SAML configured at all -- plain sign-out still works
    assert_response :redirect

    get user_saml_slo_callback_path, params: {SAMLResponse: "whatever"}
    assert_response :not_found
  end
end
