# frozen_string_literal: true

# SPEC-0001 §4.6: LDAP/SAML config lives in the DB, edited via /admin/authentication, not
# Settings/PWP__ env vars like the rest of the app -- a deliberate exception for this feature so
# an operator without deploy access can self-service it. Exactly one row is expected to ever
# exist (see AuthenticationSetting.current); columns are prefixed by provider (ldap_*) so the
# same singleton row can grow SAML columns (saml_*) in Fase 3 without a new table.
#
# `enforce_sso` lives at the top level (not under ldap_*/saml_*): per SPEC-0001 §3.1 it's a
# single instance-wide flag independent of which SSO method is configured.
class CreateAuthenticationSettings < ActiveRecord::Migration[8.1]
  def change
    create_table :authentication_settings do |t|
      t.boolean :ldap_enabled, default: false, null: false
      t.string :ldap_host
      t.integer :ldap_port, default: 389
      t.string :ldap_encryption, default: "starttls" # plain | simple_tls | starttls
      t.string :ldap_bind_dn
      t.text :ldap_bind_password # encrypted at rest, see AuthenticationSetting (ActiveRecord::Encryption)
      t.string :ldap_base_dn
      t.string :ldap_uid_attribute, default: "uid"
      t.string :ldap_email_attribute, default: "mail"
      t.string :ldap_group_attribute, default: "memberOf"
      t.string :ldap_group_base_dn

      t.boolean :enforce_sso, default: false, null: false

      t.timestamps
    end
  end
end
