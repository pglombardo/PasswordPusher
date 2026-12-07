# frozen_string_literal: true

# SPEC-0001 §3.3 RBAC matrix, applied to a Push:
# - owner / instance-scope admin: full control over every push (User#admin?).
# - team-scoped "admin" (Membership#role on the push's team): full control within that team.
# - team-scoped "auditor": can see the push exists, but never the decrypted payload.
# - everyone else (plain member, or no membership at all): only their own pushes.
class PushPolicy < ApplicationPolicy
  def show?
    creator? || instance_admin? || team_admin? || team_auditor?
  end

  # Stricter than #show?: a team auditor can see that the push exists, but SPEC-0001 §3.3 is
  # explicit that an auditor "nunca vê o payload descriptografado" -- callers that render or
  # decrypt payload/note/passphrase must check this instead of #show?.
  def view_payload?
    return creator? if team_auditor?

    show?
  end

  def create?
    user.present?
  end

  def update?
    creator? || instance_admin? || team_admin?
  end

  def destroy?
    update?
  end

  private

  def creator?
    user.present? && record.user_id.present? && record.user_id == user.id
  end

  # Full instance control, or instance-scope admin ("admin de instância = admin de todas as
  # teams" per SPEC-0001 §3.3) -- both are true for User#admin?.
  def instance_admin?
    user&.admin?
  end

  def membership
    return nil if user.nil? || record.team_id.nil?

    @membership ||= Membership.find_by(user: user, team_id: record.team_id)
  end

  def team_admin?
    membership&.role == "admin"
  end

  def team_auditor?
    membership&.role == "auditor"
  end
end
