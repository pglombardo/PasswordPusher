# frozen_string_literal: true

# SPEC-0001 §3.3: Team CRUD and membership management. Only the instance owner/admin can create
# or delete teams; a team-scoped "admin" can manage (rename, manage members of) their own team but
# not create new ones or delete the one they manage.
class TeamPolicy < ApplicationPolicy
  def index?
    user.present?
  end

  def show?
    instance_admin? || member?
  end

  def create?
    instance_admin?
  end

  def update?
    instance_admin? || team_admin?
  end

  def manage_members?
    update?
  end

  def destroy?
    instance_admin? && !record.default_team?
  end

  class Scope < Scope
    # The teams list (/teams) a regular user sees: only the ones they belong to. Instance
    # admin/owner sees every team, same as /admin/teams.
    def resolve
      return scope.all if user&.admin?
      return scope.none if user.nil?

      scope.joins(:memberships).where(memberships: {user_id: user.id}).distinct
    end
  end

  private

  def instance_admin?
    user&.admin?
  end

  def membership
    return nil if user.nil?

    @membership ||= Membership.find_by(user: user, team: record)
  end

  def member?
    membership.present?
  end

  def team_admin?
    membership&.role == "admin"
  end
end
