# frozen_string_literal: true

require "test_helper"

class TeamAuditLogTest < ActiveSupport::TestCase
  setup do
    @team = Team.create!(name: "XPTO", slug: "xpto")
  end

  test "kind must be one of the known values" do
    log = TeamAuditLog.new(team: @team, kind: "membership_added", details: "bob@example.org as member")
    assert log.valid?

    invalid = TeamAuditLog.new(team: @team, kind: :invalid_kind, details: "x")
    assert_not invalid.valid?
  end

  test "user is optional, for a system-initiated event" do
    log = TeamAuditLog.create!(team: @team, kind: "membership_added", details: "bob@example.org as member")
    assert_nil log.user
    assert_equal "system", log.actor_name
  end

  test "actor_name is the acting user's email when present" do
    log = TeamAuditLog.create!(team: @team, user: users(:luca), kind: "membership_removed", details: "bob@example.org")
    assert_equal users(:luca).email, log.actor_name
  end
end
