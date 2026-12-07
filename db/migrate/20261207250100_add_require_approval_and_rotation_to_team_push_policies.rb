# frozen_string_literal: true

class AddRequireApprovalAndRotationToTeamPushPolicies < ActiveRecord::Migration[8.1]
  def change
    add_column :team_push_policies, :require_approval, :boolean, null: false, default: false
    add_column :team_push_policies, :rotation_reminder_days, :integer
  end
end
