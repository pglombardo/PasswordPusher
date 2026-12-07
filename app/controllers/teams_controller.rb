# frozen_string_literal: true

# Self-service area for a regular signed-in user -- see config/routes/teams.rb for why this
# exists. Distinct from Admin::TeamsController (/admin/teams), which is instance-admin-only and
# only ever managed name/slug, not members or pushes.
class TeamsController < BaseController
  before_action :authenticate_user!
  before_action :set_team, only: [:show]

  def index
    @teams = policy_scope(Team).includes(:memberships).order(:name)
  end

  def show
    authorize @team

    @can_manage_members = policy(@team).manage_members?
    @membership = Membership.find_by(user: current_user, team: @team)

    @pushes = PushPolicy::Scope.new(current_user, @team.pushes).resolve
      .includes(:user)
      .order(created_at: :desc)
      .page(params[:page])

    if @can_manage_members
      @members = @team.memberships.includes(:user).order(:role)
      @team_audit_logs = @team.team_audit_logs.includes(:user).order(created_at: :desc).limit(50)
      @pending_approvals = @team.pushes.where(pending_approval: true).includes(:user).order(created_at: :asc)
    end
  end

  private

  def set_team
    @team = Team.find(params[:id])
  end
end
