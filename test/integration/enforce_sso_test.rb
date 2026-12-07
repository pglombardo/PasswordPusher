# frozen_string_literal: true

require "test_helper"

# SPEC-0001 §3.1/§4.7/§4.8 (Fase 4): enforce_sso must never be able to lock everyone out --
# the instance owner always has a local "break-glass" path, independent of LDAP/SAML state.
class EnforceSsoTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  setup do
    @member = users(:one) # password: "password12345", default (non-owner) instance_role
  end

  teardown do
    AuthenticationSetting.current.update!(enforce_sso: false)
  end

  test "local login works normally for a non-owner when enforce_sso is off" do
    post user_session_path, params: {user: {email: @member.email, password: "password12345"}}

    assert_response :see_other
    follow_redirect!
    assert_equal @member, controller.current_user
  end

  test "enforce_sso blocks local login for a non-owner, even with the correct password, and logs it" do
    AuthenticationSetting.current.update!(enforce_sso: true)

    assert_difference -> { AuthenticationEvent.where(event: "login_failure", provider: "local").count }, 1 do
      post user_session_path, params: {user: {email: @member.email, password: "password12345"}}
    end

    assert_response :redirect
    assert_match(/single sign-on/, flash[:alert])
    follow_redirect!
    assert_nil controller.current_user
  end

  test "enforce_sso does not block an unknown email -- the normal invalid-credentials flow still runs" do
    AuthenticationSetting.current.update!(enforce_sso: true)

    post user_session_path, params: {user: {email: "nobody@example.org", password: "whatever"}}

    assert_response :unprocessable_content
    assert_nil controller.current_user
  end

  test "enforce_sso still lets the instance owner sign in locally -- break-glass" do
    AuthenticationSetting.current.update!(enforce_sso: true)
    @member.update!(instance_role: "owner")

    post user_session_path, params: {user: {email: @member.email, password: "password12345"}}

    assert_response :see_other
    follow_redirect!
    assert_equal @member, controller.current_user
  end

  test "break-glass still works even with LDAP configured and pointed at an unreachable host" do
    AuthenticationSetting.current.update!(
      enforce_sso: true,
      ldap_enabled: true,
      ldap_host: "ldap.invalid.example.org",
      ldap_base_dn: "ou=people,dc=example,dc=org",
      ldap_bind_dn: "cn=svc,dc=example,dc=org",
      ldap_bind_password: "s3cr3t",
      ldap_uid_attribute: "uid",
      ldap_email_attribute: "mail"
    )
    @member.update!(instance_role: "owner")

    post user_session_path, params: {user: {email: @member.email, password: "password12345"}}

    assert_response :see_other
    follow_redirect!
    assert_equal @member, controller.current_user
  end

  test "the login page hides the local form behind a break-glass disclosure once enforce_sso is on" do
    get new_user_session_path
    assert_select "input#user_email"
    assert_select "details", count: 0

    AuthenticationSetting.current.update!(enforce_sso: true)

    get new_user_session_path
    assert_select "details summary", text: "Instance owner emergency sign-in"
    assert_select "details input#user_email"
  end

  test "enforce_sso does not affect API access via Bearer token" do
    get "/p/active.json",
      headers: {"Accept" => "application/json", "Authorization" => "Bearer #{api_token_for(@member)}"}
    assert_response :success

    AuthenticationSetting.current.update!(enforce_sso: true)

    get "/p/active.json",
      headers: {"Accept" => "application/json", "Authorization" => "Bearer #{api_token_for(@member)}"}
    assert_response :success
  end
end
