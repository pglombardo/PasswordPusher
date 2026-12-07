# frozen_string_literal: true

require "test_helper"

class PushPolicyTest < ActiveSupport::TestCase
  setup do
    @team = Team.create!(name: "XPTO", slug: "xpto")
    @creator = users(:luca)
    @push = pushes(:test_push)
    @push.update!(user: @creator, team: @team)
  end

  test "the creator can see, update, destroy and view the payload of their own push" do
    policy = PushPolicy.new(@creator, @push)

    assert policy.show?
    assert policy.view_payload?
    assert policy.update?
    assert policy.destroy?
    assert policy.create?
  end

  test "an instance owner/admin has full control over any push" do
    owner = users(:mr_admin)
    policy = PushPolicy.new(owner, @push)

    assert policy.show?
    assert policy.view_payload?
    assert policy.update?
    assert policy.destroy?
  end

  test "a team admin has full control over pushes in their team" do
    team_admin = users(:two)
    Membership.create!(user: team_admin, team: @team, role: "admin")
    policy = PushPolicy.new(team_admin, @push)

    assert policy.show?
    assert policy.view_payload?
    assert policy.update?
    assert policy.destroy?
  end

  test "a team auditor can see the push exists but never its payload, and cannot edit it" do
    auditor = users(:two)
    Membership.create!(user: auditor, team: @team, role: "auditor")
    policy = PushPolicy.new(auditor, @push)

    assert policy.show?
    assert_not policy.view_payload?
    assert_not policy.update?
    assert_not policy.destroy?
  end

  test "a plain member of the same team has no access to someone else's push" do
    member = users(:two)
    Membership.create!(user: member, team: @team, role: "member")
    policy = PushPolicy.new(member, @push)

    assert_not policy.show?
    assert_not policy.view_payload?
    assert_not policy.update?
    assert_not policy.destroy?
  end

  test "a user with no relationship to the push or its team has no access" do
    stranger = users(:giuliana)
    policy = PushPolicy.new(stranger, @push)

    assert_not policy.show?
    assert_not policy.view_payload?
    assert_not policy.update?
    assert_not policy.destroy?
  end

  test "an instance admin can approve/reject a push they did not create" do
    admin = users(:mr_admin)
    assert PushPolicy.new(admin, @push).approve?
    assert PushPolicy.new(admin, @push).reject?
  end

  test "a team admin can approve/reject a push they did not create" do
    team_admin = users(:two)
    Membership.create!(user: team_admin, team: @team, role: "admin")
    assert PushPolicy.new(team_admin, @push).approve?
  end

  test "the creator can never approve or reject their own push, even as an admin" do
    @push.update!(user: users(:mr_admin))
    policy = PushPolicy.new(users(:mr_admin), @push)

    assert_not policy.approve?
    assert_not policy.reject?
  end

  test "a team auditor or plain member cannot approve a push" do
    auditor = users(:two)
    Membership.create!(user: auditor, team: @team, role: "auditor")
    assert_not PushPolicy.new(auditor, @push).approve?
  end

  test "a push with no team falls back to creator-only access" do
    @push.update!(team: nil)
    policy = PushPolicy.new(users(:two), @push)

    assert_not policy.show?
  end

  test "any signed-in user can create a push; a guest cannot" do
    assert PushPolicy.new(users(:two), Push.new).create?
    assert_not PushPolicy.new(nil, Push.new).create?
  end

  test "Scope: a plain member only sees their own pushes" do
    member = users(:two)
    Membership.create!(user: member, team: @team, role: "member")
    own_push = Push.create!(kind: "text", user: member, team: @team, payload: "secret")

    resolved = PushPolicy::Scope.new(member, Push.all).resolve

    assert_includes resolved, own_push
    assert_not_includes resolved, @push
  end

  test "Scope: a team admin sees every push in their team, not just their own" do
    team_admin = users(:two)
    Membership.create!(user: team_admin, team: @team, role: "admin")

    resolved = PushPolicy::Scope.new(team_admin, Push.all).resolve

    assert_includes resolved, @push
  end

  test "Scope: a team auditor also sees every push in their team" do
    auditor = users(:two)
    Membership.create!(user: auditor, team: @team, role: "auditor")

    resolved = PushPolicy::Scope.new(auditor, Push.all).resolve

    assert_includes resolved, @push
  end

  test "Scope: an instance owner/admin sees every push" do
    other_push = Push.create!(kind: "text", user: users(:giuliana), payload: "secret")

    resolved = PushPolicy::Scope.new(users(:mr_admin), Push.all).resolve

    assert_includes resolved, @push
    assert_includes resolved, other_push
  end
end
