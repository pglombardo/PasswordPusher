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

    @members = @team.memberships.includes(:user).order(:role) if @can_manage_members
  end

  private

  def set_team
    @team = Team.find(params[:id])
  end
end
