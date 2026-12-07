# frozen_string_literal: true

require "test_helper"

module Admin
  class GroupMappingsControllerTest < ActionDispatch::IntegrationTest
    include Devise::Test::IntegrationHelpers

    setup do
      @owner = users(:mr_admin)
      @team = Team.create!(name: "XPTO", slug: "xpto")
      sign_in @owner
    end

    test "instance admin can create a group mapping" do
      assert_difference("GroupMapping.count", 1) do
        post admin_team_group_mappings_path(@team), params: {group_mapping: {external_group: "pwpush-xpto", role: "member"}}
      end

      assert_redirected_to admin_team_group_mappings_path(@team)
      assert_equal "pwpush-xpto", @team.group_mappings.last.external_group

      log = @team.team_audit_logs.last
      assert_equal "group_mapping_created", log.kind
      assert_equal @owner, log.user
      assert_match "pwpush-xpto", log.details
    end

    test "external_group must be unique across the whole instance" do
      GroupMapping.create!(external_group: "pwpush-xpto", team: @team, role: "member")
      other_team = Team.create!(name: "QWERTY", slug: "qwerty")

      assert_no_difference("GroupMapping.count") do
        post admin_team_group_mappings_path(other_team), params: {group_mapping: {external_group: "pwpush-xpto", role: "admin"}}
      end

      assert_response :unprocessable_entity
    end

    test "instance admin can update the role of a group mapping" do
      mapping = GroupMapping.create!(external_group: "pwpush-xpto", team: @team, role: "member")

      patch admin_team_group_mapping_path(@team, mapping), params: {group_mapping: {role: "admin"}}

      assert_redirected_to admin_team_group_mappings_path(@team)
      assert_equal "admin", mapping.reload.role

      log = @team.team_audit_logs.last
      assert_equal "group_mapping_updated", log.kind
    end

    test "instance admin can delete a group mapping" do
      mapping = GroupMapping.create!(external_group: "pwpush-xpto", team: @team, role: "member")

      assert_difference("GroupMapping.count", -1) do
        delete admin_team_group_mapping_path(@team, mapping)
      end

      log = @team.team_audit_logs.last
      assert_equal "group_mapping_destroyed", log.kind
      assert_equal "pwpush-xpto", log.details
    end

    test "a non-admin cannot access group mappings" do
      sign_out @owner
      sign_in users(:luca)

      get admin_team_group_mappings_path(@team)

      assert_response :not_found
    end
  end
end
