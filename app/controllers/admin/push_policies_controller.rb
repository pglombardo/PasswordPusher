# frozen_string_literal: true

module Admin
  # Lets an instance admin/owner set a Team's TeamPushPolicy -- see that model's own comment, and
  # Push#check_team_push_policy for how it's enforced. A singular resource (at most one policy per
  # Team), created lazily here rather than for every Team up front.
  class PushPoliciesController < ::AdminController
    include LogTeamEvents

    before_action :set_team
    before_action :set_push_policy

    def edit
    end

    # "Preview Impact" (params[:commit] == "preview") checks the submitted-but-unsaved values
    # against the team's own currently-active pushes and re-renders the form with a report,
    # writing nothing -- so an admin can see what a tightened policy would break before applying
    # it. Any other submit ("Save Policy") persists as before.
    def update
      @push_policy.assign_attributes(push_policy_params)

      if params[:commit] == "preview"
        @push_policy.valid?
        @dry_run_violations = @team.pushes.where(expired: false).includes(:user).filter_map { |push|
          violations = @push_policy.violations_for(push)
          [push, violations] if violations.any?
        }
        render :edit
        return
      end

      if @push_policy.save
        log_team_event(@team, :push_policy_updated, summarize(@push_policy))
        redirect_to admin_teams_path, notice: "#{@team.name}'s push policy has been updated."
      else
        render :edit, status: :unprocessable_entity
      end
    end

    private

    def set_team
      @team = Team.find(params[:team_id])
    end

    def set_push_policy
      @push_policy = @team.push_policy || @team.build_push_policy
    end

    def push_policy_params
      permitted = params.require(:team_push_policy).permit(:max_expire_after_days, :max_expire_after_views, :require_passphrase,
        :require_approval, :rotation_reminder_days, allowed_kinds: [])
      permitted[:allowed_kinds] = permitted[:allowed_kinds].reject(&:blank?).join(",") if permitted.key?(:allowed_kinds)
      permitted
    end

    def summarize(policy)
      [
        "max_expire_after_days=#{policy.max_expire_after_days || "none"}",
        "max_expire_after_views=#{policy.max_expire_after_views || "none"}",
        "require_passphrase=#{policy.require_passphrase?}",
        "require_approval=#{policy.require_approval?}",
        "rotation_reminder_days=#{policy.rotation_reminder_days || "none"}",
        "allowed_kinds=#{policy.allowed_kinds.presence || "all"}"
      ].join(", ")
    end
  end
end
