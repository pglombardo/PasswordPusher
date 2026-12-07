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
end
