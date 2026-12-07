# frozen_string_literal: true

# SPEC-0001 Fase 3: SAML columns on the same AuthenticationSetting singleton row LDAP already
# uses (see db/migrate/20261207160000_create_authentication_settings.rb for why one row, one
# table, provider-prefixed columns).
#
# saml_idp_sso_url/saml_idp_cert are not admin-entered directly -- they're parsed out of the
# IdP metadata XML at saml_idp_metadata_url by Pwpush::Identity::SamlMetadataFetcher (triggered by
# an admin action, "Fetch IdP metadata", not a periodic job -- see the Fase 3 environment/scope
# note in docs/specs/0001-ldap-saml-sso-rbac.md for why a scheduled refresh job was left out of
# this pass).
class AddSamlToAuthenticationSettings < ActiveRecord::Migration[8.1]
  def change
    add_column :authentication_settings, :saml_enabled, :boolean, default: false, null: false
    add_column :authentication_settings, :saml_idp_metadata_url, :string
    add_column :authentication_settings, :saml_idp_sso_url, :string
    add_column :authentication_settings, :saml_idp_cert, :text
    add_column :authentication_settings, :saml_sp_entity_id, :string
    add_column :authentication_settings, :saml_attribute_email, :string, default: "email"
    add_column :authentication_settings, :saml_attribute_name, :string, default: "name"
    add_column :authentication_settings, :saml_attribute_groups, :string, default: "groups"
  end
end
