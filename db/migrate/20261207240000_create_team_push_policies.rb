# frozen_string_literal: true

# SPEC-0001 follow-up: lets an instance admin constrain what a Team's own pushes may look like --
# a maximum expiration, a mandatory passphrase, or a restricted set of allowed Push kinds -- so a
# Team's own admin (who can create pushes freely otherwise) can't silently exceed the access-
# management team's security baseline. One row per Team at most (see the unique index), created
# lazily on first edit rather than for every Team up front.
class CreateTeamPushPolicies < ActiveRecord::Migration[8.1]
  def change
    create_table :team_push_policies do |t|
      t.references :team, null: false, foreign_key: true, index: {unique: true}
      t.integer :max_expire_after_days
      t.integer :max_expire_after_views
      t.boolean :require_passphrase, null: false, default: false
      t.string :allowed_kinds, null: false, default: ""

      t.timestamps
    end
  end
end
