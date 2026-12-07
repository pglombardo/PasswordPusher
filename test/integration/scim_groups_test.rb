# frozen_string_literal: true

require "test_helper"

class ScimGroupsTest < ActionDispatch::IntegrationTest
  def scim_headers(token)
    {"Authorization" => "Bearer #{token}", "Content-Type" => Scim::BaseController::SCIM_CONTENT_TYPE}
  end

  def make_scim_ready!
    AuthenticationSetting.current.update!(scim_enabled: true)
    AuthenticationSetting.current.regenerate_scim_bearer_token!
  end

  test "creates a group with members, then syncs membership via PATCH add/remove" do
    token = make_scim_ready!
    headers = scim_headers(token)
    alice = User.create!(email: "alice@example.org", password: SecureRandom.hex(32), confirmed_at: Time.current)
    bob = User.create!(email: "bob@example.org", password: SecureRandom.hex(32), confirmed_at: Time.current)

    post scim_groups_path,
      params: {displayName: "Engineering", members: [{value: alice.id.to_s}]}.to_json,
      headers: headers
    assert_response :created
    body = JSON.parse(response.body)
    assert_equal "Engineering", body["displayName"]
    assert_equal [alice.id.to_s], body["members"].map { |m| m["value"] }
    team = Team.find(body["id"])
    assert Membership.exists?(team: team, user: alice, source: "scim", role: "member")

    patch scim_group_path(team.id),
      params: {Operations: [{op: "add", path: "members", value: [{value: bob.id.to_s}]}]}.to_json,
      headers: headers
    assert_response :success
    assert_equal [alice.id, bob.id].sort, Membership.where(team: team, source: "scim").pluck(:user_id).sort

    patch scim_group_path(team.id),
      params: {Operations: [{op: "remove", path: "members", value: [{value: alice.id.to_s}]}]}.to_json,
      headers: headers
    assert_response :success
    assert_equal [bob.id], Membership.where(team: team, source: "scim").pluck(:user_id)
  end

  test "a manually-granted membership is untouched by SCIM's own group sync" do
    token = make_scim_ready!
    alice = User.create!(email: "alice2@example.org", password: SecureRandom.hex(32), confirmed_at: Time.current)
    team = Team.create!(name: "Ops", slug: "ops")
    Membership.create!(team: team, user: alice, role: "admin", source: "manual")

    patch scim_group_path(team.id),
      params: {Operations: [{op: "replace", path: "members", value: []}]}.to_json,
      headers: scim_headers(token)
    assert_response :success

    assert Membership.exists?(team: team, user: alice, source: "manual")
  end

  test "DELETE clears only this group's SCIM memberships, not the Team itself" do
    token = make_scim_ready!
    alice = User.create!(email: "alice3@example.org", password: SecureRandom.hex(32), confirmed_at: Time.current)
    team = Team.create!(name: "Sales", slug: "sales")
    Membership.create!(team: team, user: alice, role: "member", source: "scim")

    delete scim_group_path(team.id), headers: scim_headers(token)
    assert_response :no_content

    assert Team.exists?(team.id)
    assert_not Membership.exists?(team: team, user: alice)
  end

  test "finds an existing group by displayName filter instead of creating a duplicate" do
    token = make_scim_ready!
    team = Team.create!(name: "Support", slug: "support")

    get scim_groups_path, params: {filter: 'displayName eq "Support"'}, headers: scim_headers(token)
    assert_response :success
    assert_equal 1, JSON.parse(response.body)["totalResults"]
    assert_equal team.id.to_s, JSON.parse(response.body)["Resources"].first["id"]
  end
end
