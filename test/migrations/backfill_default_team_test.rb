# frozen_string_literal: true

require "test_helper"
require Rails.root.join("db/migrate/20261207150600_backfill_default_team.rb")

class BackfillDefaultTeamTest < ActiveSupport::TestCase
  test "up creates a Default team and migrates existing users and pushes into it" do
    assert_nil Team.default

    BackfillDefaultTeam.new.up

    default_team = Team.default
    assert default_team
    assert_equal "default", default_team.slug
    assert default_team.default_team?

    User.find_each do |user|
      assert Membership.exists?(user: user, team: default_team),
        "expected #{user.email} to be a member of the Default team"
    end

    Push.find_each do |push|
      assert_equal default_team.id, push.team_id
    end
  end

  test "up is idempotent" do
    BackfillDefaultTeam.new.up

    assert_no_difference -> { Team.count } do
      assert_no_difference -> { Membership.count } do
        BackfillDefaultTeam.new.up
      end
    end
  end

  test "up does not reassign a push that already belongs to a non-default team" do
    custom_team = Team.create!(name: "XPTO", slug: "xpto")
    push = pushes(:test_push)
    push.update!(team: custom_team)

    BackfillDefaultTeam.new.up

    assert_equal custom_team.id, push.reload.team_id
  end

  test "down removes the Default team and its memberships, and clears push team_id" do
    BackfillDefaultTeam.new.up
    default_team_id = Team.default.id

    BackfillDefaultTeam.new.down

    assert_nil Team.default
    assert_not Team.exists?(default_team_id)
    assert_empty Membership.where(team_id: default_team_id)
    assert_empty Push.where(team_id: default_team_id)
  end

  test "down is a no-op when there is no Default team" do
    assert_nil Team.default

    assert_nothing_raised { BackfillDefaultTeam.new.down }
  end
end
