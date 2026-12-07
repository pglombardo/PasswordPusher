# frozen_string_literal: true

require "test_helper"

class GroupMappingTest < ActiveSupport::TestCase
  setup do
    @team = Team.create!(name: "XPTO", slug: "xpto")
  end

  test "external_group is required and unique" do
    GroupMapping.create!(external_group: "pwpush-xpto", team: @team, role: "member")

    duplicate = GroupMapping.new(external_group: "pwpush-xpto", team: @team, role: "admin")
    assert_not duplicate.valid?
    assert_includes duplicate.errors[:external_group], "has already been taken"
  end

  test "role must be a valid team-scoped Membership role" do
    mapping = GroupMapping.new(external_group: "pwpush-owners", team: @team, role: "owner")
    assert_not mapping.valid?
    assert_includes mapping.errors[:role], "is not within the available options"

    mapping.role = "admin"
    assert mapping.valid?
  end

  test "defaults to the member role" do
    mapping = GroupMapping.create!(external_group: "pwpush-qwerty", team: @team)
    assert_equal "member", mapping.role
  end
end
