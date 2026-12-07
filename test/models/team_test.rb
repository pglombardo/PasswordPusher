# frozen_string_literal: true

require "test_helper"

class TeamTest < ActiveSupport::TestCase
  test "requires a name and a unique, slug-formatted slug" do
    team = Team.new(name: "", slug: "")
    assert_not team.valid?
    assert_includes team.errors[:name], "cannot be left blank"
    assert_includes team.errors[:slug], "cannot be left blank"

    team.name = "XPTO"
    team.slug = "Not A Slug!"
    assert_not team.valid?
    assert_includes team.errors[:slug], "is not valid"

    team.slug = "xpto"
    assert team.valid?

    Team.create!(name: "XPTO", slug: "xpto")
    duplicate = Team.new(name: "XPTO Again", slug: "xpto")
    assert_not duplicate.valid?
    assert_includes duplicate.errors[:slug], "has already been taken"
  end

  test ".default returns the team flagged as default_team" do
    assert_nil Team.default

    Team.create!(name: "XPTO", slug: "xpto")
    default_team = Team.create!(name: "Default", slug: "default", default_team: true)

    assert_equal default_team, Team.default
  end

  test "memberships and users associations" do
    team = Team.create!(name: "XPTO", slug: "xpto")
    user = users(:luca)
    Membership.create!(user: user, team: team, role: "member")

    assert_includes team.users, user
    assert_equal 1, team.memberships.count
  end

  test "destroying a team nullifies its pushes' team_id instead of destroying them" do
    team = Team.create!(name: "XPTO", slug: "xpto")
    push = pushes(:test_push)
    push.update!(team: team)

    team.destroy!

    assert_nil push.reload.team_id
  end

  test "the default team cannot be destroyed" do
    default_team = Team.create!(name: "Default", slug: "default", default_team: true)

    assert_not default_team.destroy
    assert_includes default_team.errors[:base], "the Default team cannot be deleted"
    assert Team.exists?(default_team.id)
  end
end
