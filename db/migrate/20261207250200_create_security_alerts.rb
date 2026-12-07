# frozen_string_literal: true

# Anomaly detection output -- see AuditLog#check_for_anomalies. push/user are both optional:
# a multi_ip_access alert centers on a push, a bulk_payload_access alert centers on a user; kept
# in one table since both are "something unusual happened on view" and an admin wants one list.
class CreateSecurityAlerts < ActiveRecord::Migration[8.1]
  def change
    create_table :security_alerts do |t|
      t.integer :kind, null: false
      t.references :push, foreign_key: true
      t.references :user, foreign_key: true
      t.string :details, null: false, default: ""
      t.datetime :resolved_at

      t.timestamps
    end

    add_index :security_alerts, :kind
    add_index :security_alerts, :resolved_at
  end
end
