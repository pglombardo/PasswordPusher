# frozen_string_literal: true

require "test_helper"

class AdminTeamsTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  test "admin routes for teams are not available to unauthenticated or non-admin users" do
    team = Team.create!(name: "XPTO", slug: "xpto")

    get admin_teams_path
    assert_response :not_found

    sign_in users(:luca)

    get admin_teams_path
    assert_response :not_found

    get edit_admin_team_path(team)
    assert_response :not_found
  end

  test "an admin can list, create, edit and delete a team" do
    sign_in users(:mr_admin)

    get admin_teams_path
    assert_response :success
    assert_select "a", text: "New Team"

    assert_difference -> { Team.count }, 1 do
      post admin_teams_path, params: {team: {name: "XPTO", slug: "xpto"}}
    end
    assert_response :redirect
    team = Team.find_by!(slug: "xpto")

    get edit_admin_team_path(team)
    assert_response :success

    patch admin_team_path(team), params: {team: {name: "XPTO Renamed"}}
    assert_response :redirect
    assert_equal "XPTO Renamed", team.reload.name

    assert_difference -> { Team.count }, -1 do
      delete admin_team_path(team)
    end
    assert_response :redirect
  end

  test "creating a team with an invalid slug re-renders the form with an error" do
    sign_in users(:mr_admin)

    assert_no_difference -> { Team.count } do
      post admin_teams_path, params: {team: {name: "XPTO", slug: "Not A Slug!"}}
    end
    assert_response :unprocessable_entity
    assert_select ".alert-danger"
  end

  test "the Default team cannot be deleted from the admin UI" do
    sign_in users(:mr_admin)
    default_team = Team.create!(name: "Default", slug: "default", default_team: true)

    assert_no_difference -> { Team.count } do
      delete admin_team_path(default_team)
    end
    assert_response :redirect
    assert Team.exists?(default_team.id)
  end

  test "the admin users index shows each user's team memberships" do
    sign_in users(:mr_admin)
    team = Team.create!(name: "XPTO", slug: "xpto")
    Membership.create!(user: users(:luca), team: team, role: "admin")

    get admin_users_path
    assert_response :success
    assert_select "span.badge", text: "XPTO: admin"
  end
end
