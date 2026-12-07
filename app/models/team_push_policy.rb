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

  # Dry-run support for Admin::PushPoliciesController#update (the "Preview Impact" button) --
  # checks an already-existing, active Push against these (possibly not-yet-saved) constraints,
  # so an admin can see what a tightened policy would have broken before it's applied. Returns
  # short human strings, not ActiveModel errors: this is an admin-facing report, not a form.
  def violations_for(push)
    violations = []
    violations << I18n._("kind (%{kind}) is not allowed") % {kind: push.kind} if restricts_kind?(push.kind)
    violations << I18n._("has no passphrase") if require_passphrase? && push.passphrase.blank?

    if max_expire_after_days.present? && push.expire_after_days.present? && push.expire_after_days > max_expire_after_days
      violations << I18n._("expires after %{days} days (max %{max})") % {days: push.expire_after_days, max: max_expire_after_days}
    end

    if max_expire_after_views.present? && push.expire_after_views.present? && push.expire_after_views > max_expire_after_views
      violations << I18n._("expires after %{views} views (max %{max})") % {views: push.expire_after_views, max: max_expire_after_views}
    end

    violations
  end

  private

  def check_allowed_kinds
    unknown = allowed_kinds_list - Push.kinds.keys
    return if unknown.empty?

    errors.add(:allowed_kinds, I18n._("includes unknown push kind(s): %{kinds}") % {kinds: unknown.join(", ")})
  end
end
