# frozen_string_literal: true

class Team < ApplicationRecord
  SLUG_FORMAT = /\A[a-z0-9]+(-[a-z0-9]+)*\z/

  has_many :memberships, dependent: :destroy
  has_many :users, through: :memberships
  has_many :pushes, dependent: :nullify
  has_many :group_mappings, dependent: :destroy
  has_many :team_audit_logs, dependent: :destroy
  has_one :push_policy, class_name: "TeamPushPolicy", dependent: :destroy

  validates :name, presence: true
  validates :slug, presence: true, uniqueness: true, format: {with: SLUG_FORMAT}

  before_destroy :prevent_destroying_the_default_team

  def self.default
    find_by(default_team: true)
  end

  private

  def prevent_destroying_the_default_team
    return unless default_team?

    errors.add(:base, "the Default team cannot be deleted")
    throw :abort
  end
end
