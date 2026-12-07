# frozen_string_literal: true

# Governance trail for Team management itself (who added/removed/changed a member's role, who
# mapped/edited/removed a GroupMapping) -- distinct from AuditLog, which is push-scoped and
# belongs_to :push. details is a frozen human-readable snapshot (e.g. the acted-upon email, the
# external_group) rather than a second belongs_to, so the log survives the referenced
# user/membership/group_mapping being deleted later.
class CreateTeamAuditLogs < ActiveRecord::Migration[8.1]
  def change
    create_table :team_audit_logs do |t|
      t.references :team, null: false, foreign_key: true
      t.references :user, null: true, foreign_key: true
      t.integer :kind, null: false
      t.string :details, null: false, default: ""
      t.string :ip

      t.timestamps
    end

    add_index :team_audit_logs, :kind
  end
end
