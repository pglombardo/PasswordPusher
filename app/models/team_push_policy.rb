# frozen_string_literal: true

# A Team's own constraints on pushes created for it -- enforced in Push#check_team_push_policy.
# allowed_kinds is a comma-separated subset of Push.kinds.keys; blank means no restriction (every
# kind allowed). Named distinctly from the Pundit TeamPolicy class in app/policies -- this is data
# a Team is subject to, not an authorization check.
class TeamPushPolicy < ApplicationRecord
  belongs_to :team

  validates :team_id, uniqueness: true
  validate :check_allowed_kinds

  def allowed_kinds_list
    allowed_kinds.to_s.split(",").map(&:strip).reject(&:blank?)
  end

  def restricts_kind?(kind)
    list = allowed_kinds_list
    list.any? && !list.include?(kind.to_s)
  end

  private

  def check_allowed_kinds
    unknown = allowed_kinds_list - Push.kinds.keys
    return if unknown.empty?

    errors.add(:allowed_kinds, I18n._("includes unknown push kind(s): %{kinds}") % {kinds: unknown.join(", ")})
  end
end
