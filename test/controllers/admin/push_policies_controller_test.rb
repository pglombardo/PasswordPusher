# frozen_string_literal: true

require "test_helper"

module Admin
  class PushPoliciesControllerTest < ActionDispatch::IntegrationTest
    include Devise::Test::IntegrationHelpers

    setup do
      @owner = users(:mr_admin)
      @team = Team.create!(name: "XPTO", slug: "xpto")
      sign_in @owner
    end

    test "instance admin can create a team's push policy on first edit" do
      assert_difference("TeamPushPolicy.count", 1) do
        patch admin_team_push_policy_path(@team), params: {
          team_push_policy: {max_expire_after_days: 3, require_passphrase: "1", allowed_kinds: ["text", "url", ""]}
        }
      end

      policy = @team.reload.push_policy
      assert_equal 3, policy.max_expire_after_days
      assert policy.require_passphrase?
      assert_equal %w[text url], policy.allowed_kinds_list

      log = @team.team_audit_logs.last
      assert_equal "push_policy_updated", log.kind
    end

    test "unchecking every kind checkbox clears a previous restriction" do
      @team.create_push_policy!(allowed_kinds: "text")

      patch admin_team_push_policy_path(@team), params: {
        team_push_policy: {allowed_kinds: [""]}
      }

      assert_equal [], @team.reload.push_policy.allowed_kinds_list
    end

    test "rejects an unknown kind and re-renders the form" do
      patch admin_team_push_policy_path(@team), params: {
        team_push_policy: {allowed_kinds: ["not_a_kind"]}
      }

      assert_response :unprocessable_entity
    end

    test "a non-admin cannot access the push policy" do
      sign_out @owner
      sign_in users(:luca)

      get edit_admin_team_push_policy_path(@team)

      assert_response :not_found
    end

    # Preview Impact (dry-run)
    test "preview reports active pushes that would violate the submitted (unsaved) settings" do
      violating = Push.create!(kind: "text", payload: "secret", user: users(:luca), team: @team, expire_after_days: 30)

      patch admin_team_push_policy_path(@team), params: {
        commit: "preview",
        team_push_policy: {max_expire_after_days: 7}
      }

      assert_response :success
      assert_match(/30 days/, response.body)
      assert_nil @team.reload.push_policy
      assert_match(violating.url_token, response.body)
    end

    test "preview never persists the policy, even when the team already has one" do
      @team.create_push_policy!(max_expire_after_days: 30)

      patch admin_team_push_policy_path(@team), params: {
        commit: "preview",
        team_push_policy: {max_expire_after_days: 3}
      }

      assert_equal 30, @team.reload.push_policy.max_expire_after_days
    end

    test "preview with no violating pushes reports a clean result" do
      Push.create!(kind: "text", payload: "secret", user: users(:luca), team: @team, expire_after_days: 3)

      patch admin_team_push_policy_path(@team), params: {
        commit: "preview",
        team_push_policy: {max_expire_after_days: 7}
      }

      assert_response :success
      assert_match(/No active push/, response.body)
    end
  end
end
