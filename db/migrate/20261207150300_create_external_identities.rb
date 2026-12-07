# frozen_string_literal: true

# SPEC-0001 Fase 2/3 will populate this (LDAP bind DN / SAML NameID per user), but the table is
# created now so JIT provisioning has a stable foundation from Fase 1 onward.
#
# `raw_info` uses `t.json`, not `t.jsonb`: this app supports sqlite3, mysql2 and pg (see
# config/database.yml / Gemfile) and `jsonb` is Postgres-only. `t.json` is the Rails-portable
# choice across all three adapters (native json/jsonb on pg, JSON type on mysql2, TEXT + JSON
# serialization on sqlite3).
class CreateExternalIdentities < ActiveRecord::Migration[8.1]
  def change
    create_table :external_identities do |t|
      t.belongs_to :user, null: false, foreign_key: true
      t.string :provider, null: false # "ldap" | "saml"
      t.string :uid, null: false # bind DN (LDAP) or NameID (SAML)
      t.json :raw_info # attributes returned by the IdP, for debugging/audit

      t.timestamps
    end

    add_index :external_identities, [:provider, :uid], unique: true
  end
end
