# frozen_string_literal: true

# SPEC-0001 §3.3: instance-level user management (the /admin/users area). Not wired into
# Admin::UsersController yet (see app/policies/application_policy.rb for why) -- this is the
# forward-looking policy for when it is. It's deliberately stricter than today's controller, which
# lets any admin? user promote/revoke: granting "owner" (full instance control, per #promote) is
# itself an owner-level action. This has no effect on current behavior because every admin? user
# today is already an owner (promote has only ever granted "owner" -- see Admin::UsersController).
class UserPolicy < ApplicationPolicy
  def index?
    user&.admin?
  end

  def promote?
    user&.owner?
  end

  def revoke?
    user&.owner? && record != user
  end

  def destroy?
    user&.admin? && record != user
  end
end
