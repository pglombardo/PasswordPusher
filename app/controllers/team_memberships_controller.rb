# frozen_string_literal: true

# Self-service member management for a team-scoped admin (TeamPolicy#manage_members?) --
# previously only possible via `rails console` (Membership.create!/update!/destroy). Every
# membership created here has source: "manual", so JIT/SCIM sync never touches or removes it
# (Membership::SOURCES).
class TeamMembershipsController < BaseController
  include LogTeamEvents

  before_action :authenticate_user!
  before_action :set_team
  before_action :authorize_manage_members

  def create
    user = User.find_by(email: membership_params[:email]&.strip)

    if user.nil?
      redirect_to team_path(@team), alert: I18n._("No user found with that email.")
      return
    end

    membership = @team.memberships.find_or_initialize_by(user: user)
    newly_added = membership.new_record?
    membership.assign_attributes(role: membership_params[:role], source: "manual")

    if membership.save
      kind = newly_added ? :membership_added : :membership_role_changed
      log_team_event(@team, kind, "#{user.email} as #{membership.role}")
      redirect_to team_path(@team), notice: I18n._("%{email} has been added to %{team} as %{role}.") % {email: user.email, team: @team.name, role: membership.role}
    else
      redirect_to team_path(@team), alert: membership.errors.full_messages.to_sentence
    end
  end

  def update
    membership = @team.memberships.find(params[:id])

    if membership.update(role: membership_params[:role])
      log_team_event(@team, :membership_role_changed, "#{membership.user.email} to #{membership.role}")
      redirect_to team_path(@team), notice: I18n._("%{email}'s role has been updated to %{role}.") % {email: membership.user.email, role: membership.role}
    else
      redirect_to team_path(@team), alert: membership.errors.full_messages.to_sentence
    end
  end

  def destroy
    membership = @team.memberships.find(params[:id])
    email = membership.user.email

    membership.destroy
    log_team_event(@team, :membership_removed, email)

    redirect_to team_path(@team), notice: I18n._("%{email} has been removed from %{team}.") % {email: email, team: @team.name}
  end

  private

  def set_team
    @team = Team.find(params[:team_id])
  end

  def authorize_manage_members
    authorize @team, :manage_members?
  end

  def membership_params
    params.require(:membership).permit(:email, :role)
  end
end
