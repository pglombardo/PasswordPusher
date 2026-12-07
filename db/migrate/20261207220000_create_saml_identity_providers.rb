# frozen_string_literal: true

# Fase 5: Multi-IdP. A collection of *additional* SAML providers, alongside (not replacing) the
# original Fase 3/4/5 singleton SAML config still on AuthenticationSetting -- see SamlIdentityProvider
# for why this keeps the already-validated/pentested singleton SAML code path completely
# untouched. Column names deliberately mirror AuthenticationSetting's saml_* columns exactly:
# Pwpush::Identity::SamlAuthenticator already takes its settings object as a plain duck-typed
# argument (setting.saml_sp_entity_id, setting.saml_idp_sso_url, ...), so a SamlIdentityProvider
# row works as a drop-in replacement with zero changes to that class.
class CreateSamlIdentityProviders < ActiveRecord::Migration[8.1]
  def change
    create_table :saml_identity_providers do |t|
      t.string :name, null: false
      t.string :slug, null: false
      t.boolean :saml_enabled, default: false, null: false
      t.string :saml_sp_entity_id
      t.string :saml_idp_metadata_url
      t.string :saml_idp_sso_url
      t.string :saml_idp_slo_url
      t.text :saml_idp_cert
      t.string :saml_attribute_email, default: "email"
      t.string :saml_attribute_name, default: "name"
      t.string :saml_attribute_groups, default: "groups"

      t.timestamps
    end

    add_index :saml_identity_providers, :slug, unique: true
  end
end
