# frozen_string_literal: true

# SPEC-0001 Fase 2/3: maps an external directory group (LDAP DN or SAML group claim value) to a
# Team + role, consumed by the Fase 2/3 JIT provisioner. Created now so Team/Membership admin UI
# and the provisioner can be built independently without a schema dependency ordering problem.
class CreateGroupMappings < ActiveRecord::Migration[8.1]
  def change
    create_table :group_mappings do |t|
      t.string :external_group, null: false
      t.belongs_to :team, null: false, foreign_key: true
      t.string :role, null: false, default: "member"

      t.timestamps
    end

    add_index :group_mappings, :external_group, unique: true
  end
end
