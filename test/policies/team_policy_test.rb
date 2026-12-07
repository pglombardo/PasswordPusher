# frozen_string_literal: true

require "test_helper"

class TeamPolicyTest < ActiveSupport::TestCase
  setup do
    @team = Team.create!(name: "XPTO", slug: "xpto")
    @default_team = Team.create!(name: "Default", slug: "default", default_team: true)
  end

  test "an instance owner/admin can create, update and destroy any non-default team" do
    owner = users(:mr_admin)

    assert TeamPolicy.new(owner, Team.new).create?
    assert TeamPolicy.new(owner, @team).update?
    assert TeamPolicy.new(owner, @team).destroy?
  end

  test "even an instance owner/admin cannot destroy the Default team" do
    owner = users(:mr_admin)

    assert_not TeamPolicy.new(owner, @default_team).destroy?
  end

  test "a team admin can update their own team but cannot create or destroy teams" do
    team_admin = users(:two)
    Membership.create!(user: team_admin, team: @team, role: "admin")

    policy = TeamPolicy.new(team_admin, @team)
    assert policy.update?
    assert policy.manage_members?
    assert_not policy.create?
    assert_not policy.destroy?
  end

  test "a team admin of another team cannot update this team" do
    other_team = Team.create!(name: "QWERTY", slug: "qwerty")
    team_admin = users(:two)
    Membership.create!(user: team_admin, team: other_team, role: "admin")

    assert_not TeamPolicy.new(team_admin, @team).update?
  end

  test "a plain member can see their own team but cannot update it" do
    member = users(:two)
    Membership.create!(user: member, team: @team, role: "member")

    policy = TeamPolicy.new(member, @team)
    assert policy.show?
    assert_not policy.update?
  end

  test "a user with no membership cannot see a team they do not belong to" do
    assert_not TeamPolicy.new(users(:giuliana), @team).show?
  end

  test "Scope: a regular user only sees teams they belong to" do
    member = users(:two)
    Membership.create!(user: member, team: @team, role: "member")

    resolved = TeamPolicy::Scope.new(member, Team.all).resolve

    assert_includes resolved, @team
    assert_not_includes resolved, @default_team
  end

  test "Scope: an instance owner/admin sees every team" do
    resolved = TeamPolicy::Scope.new(users(:mr_admin), Team.all).resolve

    assert_includes resolved, @team
    assert_includes resolved, @default_team
  end

  test "Scope: a guest sees no teams" do
    resolved = TeamPolicy::Scope.new(nil, Team.all).resolve

    assert_empty resolved
  end
end
