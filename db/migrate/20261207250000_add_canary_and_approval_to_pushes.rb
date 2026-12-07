# frozen_string_literal: true

# Three independent additions to Push, bundled in one migration since they're all plain columns
# with no cross-dependency:
# - is_canary: a decoy push an instance admin plants on purpose; viewing it should never happen,
#   so AuditLog#check_for_anomalies alerts the moment it is (see that model).
# - pending_approval/approved_by/approved_at: maker-checker (TeamPushPolicy#require_approval?) --
#   a push created under such a policy is unreadable (see PushesController#check_pending_approval)
#   until a *different* team/instance admin approves it.
# - rotation_reminder_sent_at: so RotationReminderJob (TeamPushPolicy#rotation_reminder_days)
#   sends its one nudge exactly once per push, not every time the job runs.
class AddCanaryAndApprovalToPushes < ActiveRecord::Migration[8.1]
  def change
    add_column :pushes, :is_canary, :boolean, null: false, default: false
    add_index :pushes, :is_canary

    add_column :pushes, :pending_approval, :boolean, null: false, default: false
    add_reference :pushes, :approved_by, foreign_key: {to_table: :users}
    add_column :pushes, :approved_at, :datetime

    add_column :pushes, :rotation_reminder_sent_at, :datetime
  end
end
