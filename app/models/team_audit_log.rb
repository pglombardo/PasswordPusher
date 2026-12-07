# frozen_string_literal: true

class TeamAuditLog < ApplicationRecord
  enum :kind, [:membership_added, :membership_role_changed, :membership_removed,
    :group_mapping_created, :group_mapping_updated, :group_mapping_destroyed,
    :push_policy_updated, :push_approved, :push_rejected], validate: true

  belongs_to :team
  belongs_to :user, optional: true

  def actor_name
    user&.email || "system"
  end
end
