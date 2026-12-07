# frozen_string_literal: true

require "test_helper"

class TeamsControllerTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  setup do
    @team = Team.create!(name: "XPTO", slug: "xpto")
    @member = users(:two)
    @team_admin = users(:luca)
    Membership.create!(user: @member, team: @team, role: "member")
    Membership.create!(user: @team_admin, team: @team, role: "admin")
  end

  test "index lists only the teams the signed-in user belongs to" do
    other_team = Team.create!(name: "QWERTY", slug: "qwerty")

    sign_in @member

    get teams_path

    assert_response :success
    assert_select "body", text: /XPTO/
    assert_select "body", text: /#{other_team.name}/, count: 0
  end

  test "a plain member sees only their own pushes in their team" do
    own_push = Push.create!(kind: "text", payload: "secret", user: @member, team: @team)
    other_push = Push.create!(kind: "text", payload: "secret", user: @team_admin, team: @team)

    sign_in @member
    get team_path(@team)

    assert_response :success
    assert_select "code", text: own_push.url_token
    assert_select "code", text: other_push.url_token, count: 0
  end

  test "a team admin sees every push in their team and the member management panel" do
    own_push = Push.create!(kind: "text", payload: "secret", user: @member, team: @team)

    sign_in @team_admin
    get team_path(@team)

    assert_response :success
    assert_select "code", text: own_push.url_token
    assert_select "h2", text: "Members"
  end

  test "a team admin sees the team's activity log, including a group mapping change made by an instance admin" do
    GroupMapping.create!(external_group: "pwpush-xpto", team: @team, role: "member")
    log = @team.team_audit_logs.create!(user: users(:mr_admin), kind: "group_mapping_created", details: "pwpush-xpto -> member")

    sign_in @team_admin
    get team_path(@team)

    assert_response :success
    assert_select "h2", text: "Activity Log"
    assert_select "td", text: log.details
  end

  test "a plain member does not see the activity log" do
    sign_in @member
    get team_path(@team)

    assert_response :success
    assert_select "h2", text: "Activity Log", count: 0
  end

  test "a team admin sees a push pending approval, with approve/reject actions" do
    @team.create_push_policy!(require_approval: true)
    Push.create!(kind: "text", payload: "secret", user: @member, team: @team)

    sign_in @team_admin
    get team_path(@team)

    assert_response :success
    assert_select "h2", text: "Pending Approvals"
    assert_select "button", text: "Approve"
  end

  test "a team admin cannot approve their own pending push from this view" do
    @team.create_push_policy!(require_approval: true)
    Push.create!(kind: "text", payload: "secret", user: @team_admin, team: @team)

    sign_in @team_admin
    get team_path(@team)

    assert_select "button", text: "Approve", count: 0
    assert_select "body", text: /you created this push/
  end

  test "a plain member does not see the pending approvals panel" do
    @team.create_push_policy!(require_approval: true)
    Push.create!(kind: "text", payload: "secret", user: @member, team: @team)

    sign_in @member
    get team_path(@team)

    assert_select "h2", text: "Pending Approvals", count: 0
  end

  test "a user with no membership cannot view a team they do not belong to" do
    stranger = users(:giuliana)
    sign_in stranger

    get team_path(@team)

    assert_redirected_to root_path
  end

  test "a guest is redirected to sign in" do
    get team_path(@team)

    assert_response :redirect
  end
end
