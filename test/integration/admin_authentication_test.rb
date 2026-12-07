# frozen_string_literal: true

require "test_helper"

class AdminAuthenticationTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  test "not available to unauthenticated or non-admin users" do
    get edit_admin_authentication_path
    assert_response :not_found

    sign_in users(:luca)
    get edit_admin_authentication_path
    assert_response :not_found
  end

  test "an admin who is not the owner gets 403" do
    admin = users(:two)
    admin.update!(instance_role: "admin")
    sign_in admin

    get edit_admin_authentication_path
    assert_response :forbidden
  end

  test "the owner can view and update LDAP settings" do
    sign_in users(:mr_admin)

    get edit_admin_authentication_path
    assert_response :success
    assert_select "input#authentication_setting_ldap_host"

    patch admin_authentication_path, params: {
      authentication_setting: {
        ldap_enabled: "0",
        ldap_host: "ldap.example.org",
        ldap_port: "389",
        ldap_encryption: "starttls",
        ldap_bind_dn: "cn=svc,dc=example,dc=org",
        ldap_bind_password: "s3cr3t",
        ldap_base_dn: "ou=people,dc=example,dc=org",
        ldap_uid_attribute: "uid",
        ldap_email_attribute: "mail"
      }
    }
    assert_response :redirect
    assert_equal "ldap.example.org", AuthenticationSetting.current.ldap_host
    assert_equal "s3cr3t", AuthenticationSetting.current.ldap_bind_password
  end

  test "a blank bind password on update keeps the existing one" do
    sign_in users(:mr_admin)
    AuthenticationSetting.current.update!(ldap_bind_password: "original-secret")

    patch admin_authentication_path, params: {
      authentication_setting: {ldap_host: "ldap2.example.org", ldap_bind_password: ""}
    }

    assert_equal "original-secret", AuthenticationSetting.current.ldap_bind_password
    assert_equal "ldap2.example.org", AuthenticationSetting.current.ldap_host
  end

  test "updating settings logs a config_change authentication event" do
    sign_in users(:mr_admin)

    assert_difference -> { AuthenticationEvent.where(event: "config_change").count }, 1 do
      patch admin_authentication_path, params: {authentication_setting: {ldap_host: "ldap.example.org"}}
    end
  end

  test "test_ldap_bind fails gracefully without the net-ldap gem" do
    sign_in users(:mr_admin)

    post test_ldap_bind_admin_authentication_path
    assert_response :redirect
    assert_match(/LDAP bind failed/, flash[:alert])
  end

  test "the owner can view and update SAML settings" do
    sign_in users(:mr_admin)

    get edit_admin_authentication_path
    assert_response :success
    assert_select "input#authentication_setting_saml_sp_entity_id"

    patch admin_authentication_path, params: {
      authentication_setting: {
        saml_enabled: "1",
        saml_idp_metadata_url: "https://idp.example.org/metadata",
        saml_sp_entity_id: "https://pushes.example.org"
      }
    }
    assert_response :redirect
    assert AuthenticationSetting.current.saml_enabled?
    assert_equal "https://idp.example.org/metadata", AuthenticationSetting.current.saml_idp_metadata_url
  end

  test "fetch_saml_metadata stores the parsed SSO URL and certificate from a saved metadata URL" do
    sign_in users(:mr_admin)
    AuthenticationSetting.current.update!(
      saml_enabled: true,
      saml_idp_metadata_url: "https://idp.example.org/metadata",
      saml_sp_entity_id: "https://pushes.example.org"
    )

    Pwpush::Identity::SamlMetadataFetcher.stub :fetch, Pwpush::Identity::SamlMetadataFetcher::Result.success(sso_url: "https://idp.example.org/sso", certificate: "cert-pem") do
      post fetch_saml_metadata_admin_authentication_path
    end

    assert_response :redirect
    assert_equal "https://idp.example.org/sso", AuthenticationSetting.current.saml_idp_sso_url
    assert_equal "cert-pem", AuthenticationSetting.current.saml_idp_cert
  end

  test "fetch_saml_metadata reports the error without raising when it fails" do
    sign_in users(:mr_admin)

    post fetch_saml_metadata_admin_authentication_path
    assert_response :redirect
    assert_match(/Could not fetch IdP metadata/, flash[:alert])
  end
end
