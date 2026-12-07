# frozen_string_literal: true

require "test_helper"

# SPEC-0001 §3.3: PushesController#index now uses PushPolicy::Scope (via policy_scope) instead
# of a plain user_id filter, so a team admin/auditor also sees their team's other pushes there,
# not just their own -- see app/policies/push_policy.rb's Scope class.
class TeamPushVisibilityTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  setup do
    @team = Team.create!(name: "XPTO", slug: "xpto")
    @member = users(:two)
    @team_admin = users(:luca)
    Membership.create!(user: @member, team: @team, role: "member")
    Membership.create!(user: @team_admin, team: @team, role: "admin")

    @member_push = Push.create!(kind: "text", payload: "secret", user: @member, team: @team)
  end

  test "a plain team member only sees their own push on the dashboard" do
    sign_in @member

    get pushes_path

    assert_response :success
    assert_select "code", text: @member_push.url_token
  end

  test "a team admin sees a teammate's push on the dashboard too" do
    sign_in @team_admin

    get pushes_path

    assert_response :success
    assert_select "code", text: @member_push.url_token
  end

  test "someone outside the team never sees it" do
    sign_in users(:giuliana)

    get pushes_path

    assert_response :success
    assert_select "code", text: @member_push.url_token, count: 0
  end
end
