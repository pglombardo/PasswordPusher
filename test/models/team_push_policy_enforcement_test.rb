# frozen_string_literal: true

require "test_helper"

# Push#check_team_push_policy -- enforces a Team's TeamPushPolicy (if any) on push creation.
class TeamPushPolicyEnforcementTest < ActiveSupport::TestCase
  setup do
    @user = users(:luca)
    @team = Team.create!(name: "XPTO", slug: "xpto")
  end

  test "a push with no team is never restricted" do
    push = Push.new(kind: "text", payload: "secret", user: @user)
    assert push.valid?
  end

  test "a push for a team with no policy is not restricted" do
    push = Push.new(kind: "text", payload: "secret", user: @user, team: @team)
    assert push.valid?
  end

  test "rejects a kind the team's policy does not allow" do
    @team.create_push_policy!(allowed_kinds: "text")

    push = Push.new(kind: "url", payload: "https://example.com", user: @user, team: @team)
    assert_not push.valid?
    assert_includes push.errors[:kind].join, "url"
  end

  test "allows a kind the team's policy does allow" do
    @team.create_push_policy!(allowed_kinds: "text,url")

    push = Push.new(kind: "url", payload: "https://example.com", user: @user, team: @team)
    assert push.valid?
  end

  test "rejects a push with no passphrase when the team requires one" do
    @team.create_push_policy!(require_passphrase: true)

    push = Push.new(kind: "text", payload: "secret", user: @user, team: @team)
    assert_not push.valid?
    assert push.errors[:passphrase].any?
  end

  test "accepts a push with a passphrase when the team requires one" do
    @team.create_push_policy!(require_passphrase: true)

    push = Push.new(kind: "text", payload: "secret", passphrase: "shhh", user: @user, team: @team)
    assert push.valid?
  end

  test "rejects an expiration longer than the team's maximum" do
    @team.create_push_policy!(max_expire_after_days: 3)

    push = Push.new(kind: "text", payload: "secret", user: @user, team: @team, expire_after_days: 7)
    assert_not push.valid?
    assert push.errors[:expire_after_days].any?
  end

  test "rejects a view limit higher than the team's maximum" do
    @team.create_push_policy!(max_expire_after_views: 5)

    push = Push.new(kind: "text", payload: "secret", user: @user, team: @team, expire_after_views: 50)
    assert_not push.valid?
    assert push.errors[:expire_after_views].any?
  end

  test "an update (not a create) is not re-checked against the team's policy" do
    push = Push.create!(kind: "text", payload: "secret", user: @user, team: @team)
    @team.create_push_policy!(require_passphrase: true)

    push.name = "renamed"
    assert push.valid?
  end
end
