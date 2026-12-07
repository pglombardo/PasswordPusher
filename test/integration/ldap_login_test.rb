# frozen_string_literal: true

require "test_helper"

class LdapLoginTest < ActionDispatch::IntegrationTest
  teardown do
    Settings.reload!
  end

  test "the LDAP login endpoint 404s when LDAP is not enabled" do
    post user_ldap_session_path, params: {username: "alice", password: "whatever"}
    assert_response :not_found
  end

  test "the login page shows the LDAP form only when LDAP is enabled" do
    get new_user_session_path
    assert_select "input#username", count: 0

    AuthenticationSetting.current.update!(
      ldap_enabled: true,
      ldap_host: "ldap.example.org",
      ldap_base_dn: "ou=people,dc=example,dc=org",
      ldap_bind_dn: "cn=svc,dc=example,dc=org",
      ldap_bind_password: "s3cr3t",
      ldap_uid_attribute: "uid",
      ldap_email_attribute: "mail"
    )

    get new_user_session_path
    assert_select "input#username"
  end

  test "a login attempt when enabled fails gracefully without the net-ldap gem, and logs a login_failure event" do
    AuthenticationSetting.current.update!(
      ldap_enabled: true,
      ldap_host: "ldap.example.org",
      ldap_base_dn: "ou=people,dc=example,dc=org",
      ldap_bind_dn: "cn=svc,dc=example,dc=org",
      ldap_bind_password: "s3cr3t",
      ldap_uid_attribute: "uid",
      ldap_email_attribute: "mail"
    )

    assert_no_difference -> { User.count } do
      assert_difference -> { AuthenticationEvent.where(event: "login_failure").count }, 1 do
        post user_ldap_session_path, params: {username: "alice", password: "whatever"}
      end
    end

    assert_response :redirect
    assert_equal "Invalid username or password.", flash[:alert]
  end

  test "disable_logins blocks LDAP login even when LDAP is enabled" do
    AuthenticationSetting.current.update!(
      ldap_enabled: true,
      ldap_host: "ldap.example.org",
      ldap_base_dn: "ou=people,dc=example,dc=org",
      ldap_bind_dn: "cn=svc,dc=example,dc=org",
      ldap_bind_password: "s3cr3t",
      ldap_uid_attribute: "uid",
      ldap_email_attribute: "mail"
    )
    Settings.disable_logins = true

    post user_ldap_session_path, params: {username: "alice", password: "whatever"}
    assert_response :not_found
  end
end
