# frozen_string_literal: true

# SPEC-0001 Fase 1 / Fase 1 §5 compatibility: introduces `users.instance_role` as the new source
# of truth for instance-wide privilege (owner | admin | auditor | member), replacing the single
# `admin` boolean flag.
#
# Backfill: `admin: true` -> `instance_role: "owner"` (the old single admin tier always meant full
# instance control, which is what "owner" means in the new model); everyone else -> "member"
# (the column default, so no-ops for most rows).
#
# `users.admin` is kept as a deprecated, still-populated column for this release (see User#admin?,
# which now reads `instance_role` instead) -- existing raw-SQL writers (Admin::UsersController
# promote/revoke, the first-run flow, PasswordPusher.grant_system_admin!) are updated in the same
# commit to dual-write both columns, so `User.where(admin: true)` style queries stay accurate.
# Dropping the `admin` column is left for a follow-up release per SPEC-0001 §5.
class AddInstanceRoleToUsers < ActiveRecord::Migration[8.1]
  class MigrationUser < ActiveRecord::Base
    self.table_name = "users"
  end

  def up
    add_column :users, :instance_role, :string, default: "member", null: false
    add_index :users, :instance_role

    MigrationUser.reset_column_information

    say_with_time "backfilling users.instance_role from users.admin" do
      MigrationUser.unscoped.where(admin: true).update_all(instance_role: "owner")
    end
  end

  def down
    remove_index :users, :instance_role if index_exists?(:users, :instance_role)
    remove_column :users, :instance_role
  end
end
