# frozen_string_literal: true

# Fase 5: Multi-IdP. A SAML NameID is only unique within its own IdP's namespace, not globally --
# two different companies' IdPs (SPEC-0001's own example) could coincidentally assign the same
# NameID to two different real people. provider_key disambiguates: "" (the default, matching
# every existing row) for the original singleton LDAP/SAML/OIDC providers, or a
# SamlIdentityProvider#slug for a Multi-IdP SAML login. Deliberately a non-null default instead
# of nullable -- most databases treat two NULLs as never equal in a unique index, which would
# silently stop protecting the one thing this index exists for (see
# index_external_identities_on_provider_and_uid, replaced below) for every legacy row.
class AddProviderKeyToExternalIdentities < ActiveRecord::Migration[8.1]
  def change
    add_column :external_identities, :provider_key, :string, default: "", null: false

    remove_index :external_identities, [:provider, :uid], unique: true
    add_index :external_identities, [:provider, :provider_key, :uid], unique: true, name: "index_external_identities_on_provider_and_key_and_uid"
  end
end
