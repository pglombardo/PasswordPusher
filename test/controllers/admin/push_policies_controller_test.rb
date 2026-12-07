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
  end
end
