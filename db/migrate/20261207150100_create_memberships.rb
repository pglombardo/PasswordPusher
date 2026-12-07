# frozen_string_literal: true

# SPEC-0001 Fase 1: user <-> team, with a team-scoped role (member | admin | auditor).
class CreateMemberships < ActiveRecord::Migration[8.1]
  def change
    create_table :memberships do |t|
      t.belongs_to :user, null: false, foreign_key: true
      t.belongs_to :team, null: false, foreign_key: true
      t.string :role, null: false, default: "member"

      t.timestamps
    end

    add_index :memberships, [:user_id, :team_id], unique: true
  end
end
