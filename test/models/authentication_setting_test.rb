# frozen_string_literal: true

require "test_helper"

class AuthenticationSettingTest < ActiveSupport::TestCase
  test ".current creates the singleton row on first access and reuses it afterwards" do
    assert_equal 0, AuthenticationSetting.count

    first = AuthenticationSetting.current
    assert_equal 1, AuthenticationSetting.count

    assert_equal first, AuthenticationSetting.current
    assert_equal 1, AuthenticationSetting.count
  end

  test "only one row is allowed" do
    AuthenticationSetting.current

    duplicate = AuthenticationSetting.new
    assert_not duplicate.valid?
    assert_includes duplicate.errors[:base], "only one AuthenticationSetting row is allowed"
  end

  test "ldap fields are required only when ldap_enabled is true" do
    setting = AuthenticationSetting.current
    assert setting.valid?

    setting.ldap_enabled = true
    assert_not setting.valid?
    assert_includes setting.errors[:ldap_host], "cannot be left blank"
    assert_includes setting.errors[:ldap_bind_password], "cannot be left blank"

    setting.assign_attributes(
      ldap_host: "ldap.example.org",
      ldap_base_dn: "ou=people,dc=example,dc=org",
      ldap_bind_dn: "cn=svc,dc=example,dc=org",
      ldap_bind_password: "s3cr3t",
      ldap_uid_attribute: "uid",
      ldap_email_attribute: "mail"
    )
    assert setting.valid?
  end

  test "ldap_bind_password is encrypted at rest" do
    setting = AuthenticationSetting.current
    setting.update!(ldap_bind_password: "s3cr3t")

    raw = ActiveRecord::Base.connection.select_value(
      "SELECT ldap_bind_password FROM authentication_settings WHERE id = #{setting.id}"
    )

    assert_not_equal "s3cr3t", raw
    assert_equal "s3cr3t", setting.reload.ldap_bind_password
  end

  test "ldap_encryption must be one of the supported options" do
    setting = AuthenticationSetting.current
    setting.ldap_encryption = "none"

    assert_not setting.valid?
    assert_includes setting.errors[:ldap_encryption], "is not within the available options"
  end

  test "saml fields are required only when saml_enabled is true" do
    setting = AuthenticationSetting.current
    assert setting.valid?

    setting.saml_enabled = true
    assert_not setting.valid?
    assert_includes setting.errors[:saml_idp_metadata_url], "cannot be left blank"
    assert_includes setting.errors[:saml_sp_entity_id], "cannot be left blank"

    setting.assign_attributes(
      saml_idp_metadata_url: "https://idp.example.org/metadata",
      saml_sp_entity_id: "https://pushes.example.org"
    )
    assert setting.valid?
  end

  test "saml_ready? requires saml_enabled plus a fetched SSO URL and certificate" do
    setting = AuthenticationSetting.current
    setting.update!(
      saml_enabled: true,
      saml_idp_metadata_url: "https://idp.example.org/metadata",
      saml_sp_entity_id: "https://pushes.example.org"
    )
    assert_not setting.saml_ready?

    setting.update!(saml_idp_sso_url: "https://idp.example.org/sso", saml_idp_cert: "cert")
    assert setting.saml_ready?

    setting.update!(saml_enabled: false)
    assert_not setting.saml_ready?
  end

  test "scim_ready? requires scim_enabled plus a generated bearer token" do
    setting = AuthenticationSetting.current
    setting.update!(scim_enabled: true)
    assert_not setting.scim_ready?

    setting.regenerate_scim_bearer_token!
    assert setting.scim_ready?

    setting.update!(scim_enabled: false)
    assert_not setting.scim_ready?
  end

  test "regenerate_scim_bearer_token! returns the raw token once; only its digest/hint persist" do
    setting = AuthenticationSetting.current
    token = setting.regenerate_scim_bearer_token!

    assert token.present?
    assert_not_equal token, setting.scim_bearer_token_digest
    assert setting.scim_bearer_token_valid?(token)
    assert_not setting.scim_bearer_token_valid?("#{token}x")
    assert_not setting.scim_bearer_token_valid?(nil)

    assert_includes setting.scim_bearer_token_masked, setting.scim_bearer_token_hint

    old_digest = setting.scim_bearer_token_digest
    new_token = setting.regenerate_scim_bearer_token!
    assert_not_equal token, new_token
    assert_not_equal old_digest, setting.reload.scim_bearer_token_digest
    assert_not setting.scim_bearer_token_valid?(token)
  end

  test "revoke_scim_bearer_token! clears the digest, so scim_ready? goes false" do
    setting = AuthenticationSetting.current
    setting.update!(scim_enabled: true)
    token = setting.regenerate_scim_bearer_token!
    assert setting.scim_ready?

    setting.revoke_scim_bearer_token!
    assert_not setting.scim_ready?
    assert_not setting.scim_bearer_token_valid?(token)
  end
end
