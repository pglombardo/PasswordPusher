# frozen_string_literal: true

# SPEC-0001 Fase 1: Teams & RBAC foundation.
#
# `default_team` marks the single team that pre-existing users/pushes are migrated into (see
# 20261207150600_backfill_default_team.rb). Exactly one team should have `default_team: true` at
# any time; enforced at the application level (Team.default), not a DB constraint, since
# cross-adapter partial unique indexes aren't portable (this app supports sqlite3/mysql2/pg).
class CreateTeams < ActiveRecord::Migration[8.1]
  def change
    create_table :teams do |t|
      t.string :name, null: false
      t.string :slug, null: false
      t.boolean :default_team, default: false, null: false

      t.timestamps
    end

    add_index :teams, :slug, unique: true
  end
end
