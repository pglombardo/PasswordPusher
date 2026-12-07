# frozen_string_literal: true

class Membership < ApplicationRecord
  # Team-scoped roles only. "owner" is an instance-scope concept (User#instance_role), not a
  # team-scoped one -- see SPEC-0001 §3.3.
  ROLES = %w[member admin auditor].freeze

  belongs_to :user
  belongs_to :team

  validates :role, presence: true, inclusion: {in: ROLES}
  validates :user_id, uniqueness: {scope: :team_id}
end
