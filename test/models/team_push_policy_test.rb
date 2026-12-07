# frozen_string_literal: true

require "test_helper"

class TeamPushPolicyTest < ActiveSupport::TestCase
  setup do
    @team = Team.create!(name: "XPTO", slug: "xpto")
  end

  test "allowed_kinds_list parses the comma-separated column, blank means no restriction" do
    policy = TeamPushPolicy.new(team: @team, allowed_kinds: "text, file")
    assert_equal %w[text file], policy.allowed_kinds_list

    policy.allowed_kinds = ""
    assert_equal [], policy.allowed_kinds_list
  end

  test "restricts_kind? is false when allowed_kinds is blank" do
    policy = TeamPushPolicy.new(team: @team, allowed_kinds: "")
    assert_not policy.restricts_kind?("file")
  end

  test "restricts_kind? is true only for kinds outside the allowed list" do
    policy = TeamPushPolicy.new(team: @team, allowed_kinds: "text,url")
    assert_not policy.restricts_kind?("text")
    assert policy.restricts_kind?("file")
  end

  test "rejects an unknown push kind in allowed_kinds" do
    policy = TeamPushPolicy.new(team: @team, allowed_kinds: "text,not_a_kind")
    assert_not policy.valid?
    assert_includes policy.errors[:allowed_kinds].join, "not_a_kind"
  end

  test "a team has at most one push policy" do
    @team.create_push_policy!
    assert_raises(ActiveRecord::RecordInvalid) { TeamPushPolicy.create!(team: @team) }
  end

  test "violations_for reports a restricted kind" do
    policy = TeamPushPolicy.new(team: @team, allowed_kinds: "file")
    push = Push.new(kind: "text")
    assert_includes policy.violations_for(push).join, "kind"
  end

  test "violations_for reports a missing passphrase when required" do
    policy = TeamPushPolicy.new(team: @team, require_passphrase: true)
    push = Push.new(kind: "text", passphrase: "")
    assert_includes policy.violations_for(push).join, "passphrase"

    push.passphrase = "s3cr3t"
    assert_empty policy.violations_for(push)
  end

  test "violations_for reports expiration limits over the policy's max" do
    policy = TeamPushPolicy.new(team: @team, max_expire_after_days: 7, max_expire_after_views: 5)
    push = Push.new(kind: "text", expire_after_days: 30, expire_after_views: 10)

    violations = policy.violations_for(push)
    assert_includes violations.join, "30 days"
    assert_includes violations.join, "10 views"
  end

  test "violations_for is empty for a push well within the policy" do
    policy = TeamPushPolicy.new(team: @team, max_expire_after_days: 7, max_expire_after_views: 5, allowed_kinds: "text")
    push = Push.new(kind: "text", expire_after_days: 5, expire_after_views: 3)
    assert_empty policy.violations_for(push)
  end
end
