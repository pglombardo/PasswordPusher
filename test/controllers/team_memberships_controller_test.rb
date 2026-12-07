# frozen_string_literal: true

require "test_helper"

class TeamMembershipsControllerTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  setup do
    @team = Team.create!(name: "XPTO", slug: "xpto")
    @team_admin = users(:luca)
    @member = users(:two)
    Membership.create!(user: @team_admin, team: @team, role: "admin")
  end

  test "a team admin can add an existing user to their team" do
    sign_in @team_admin

    assert_difference("Membership.count", 1) do
      post team_memberships_path(@team), params: {membership: {email: @member.email, role: "member"}}
    end

    membership = @team.memberships.find_by(user: @member)
    assert_equal "member", membership.role
    assert_equal "manual", membership.source

    log = @team.team_audit_logs.last
    assert_equal "membership_added", log.kind
    assert_equal @team_admin, log.user
    assert_match @member.email, log.details
  end

  test "adding a non-existent email does not create a membership" do
    sign_in @team_admin

    assert_no_difference("Membership.count") do
      post team_memberships_path(@team), params: {membership: {email: "nobody@example.org", role: "member"}}
    end

    assert_redirected_to team_path(@team)
  end

  test "a team admin can change a member's role" do
    membership = Membership.create!(user: @member, team: @team, role: "member")
    sign_in @team_admin

    patch team_membership_path(@team, membership), params: {membership: {role: "auditor"}}

    assert_equal "auditor", membership.reload.role

    log = @team.team_audit_logs.last
    assert_equal "membership_role_changed", log.kind
    assert_match @member.email, log.details
  end

  test "a team admin can remove a member" do
    membership = Membership.create!(user: @member, team: @team, role: "member")
    sign_in @team_admin

    assert_difference("Membership.count", -1) do
      delete team_membership_path(@team, membership)
    end

    log = @team.team_audit_logs.last
    assert_equal "membership_removed", log.kind
    assert_equal @member.email, log.details
  end

  test "a plain member cannot add or remove members of their own team" do
    Membership.create!(user: @member, team: @team, role: "member")
    sign_in @member

    assert_no_difference("Membership.count") do
      post team_memberships_path(@team), params: {membership: {email: users(:giuliana).email, role: "member"}}
    end

    assert_redirected_to root_path
  end

  test "an instance admin/owner can manage members of any team" do
    sign_in users(:mr_admin)

    assert_difference("Membership.count", 1) do
      post team_memberships_path(@team), params: {membership: {email: @member.email, role: "member"}}
    end
  end
end
