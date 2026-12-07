# frozen_string_literal: true

require "test_helper"

# Maker-checker (TeamPushPolicy#require_approval?) -- Push#set_pending_approval and #approve!.
class PushMakerCheckerTest < ActiveSupport::TestCase
  setup do
    @creator = users(:luca)
    @approver = users(:one)
    @team = Team.create!(name: "XPTO", slug: "xpto")
  end

  test "a push is not pending approval when the team has no policy" do
    push = Push.create!(kind: "text", payload: "secret", user: @creator, team: @team)
    assert_not push.pending_approval?
  end

  test "a push is not pending approval when the team's policy does not require it" do
    @team.create_push_policy!(require_approval: false)
    push = Push.create!(kind: "text", payload: "secret", user: @creator, team: @team)
    assert_not push.pending_approval?
  end

  test "a push is pending approval when the team's policy requires it" do
    @team.create_push_policy!(require_approval: true)
    push = Push.create!(kind: "text", payload: "secret", user: @creator, team: @team)
    assert push.pending_approval?
  end

  test "a push with no team is never pending approval" do
    push = Push.create!(kind: "text", payload: "secret", user: @creator)
    assert_not push.pending_approval?
  end

  test "approve! clears pending_approval and records who/when" do
    @team.create_push_policy!(require_approval: true)
    push = Push.create!(kind: "text", payload: "secret", user: @creator, team: @team)

    push.approve!(by: @approver)

    assert_not push.pending_approval?
    assert_equal @approver, push.approved_by
    assert_not_nil push.approved_at
  end
end
