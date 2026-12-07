# frozen_string_literal: true

require "test_helper"

class Pwpush::Identity::GroupMappingResolverTest < ActiveSupport::TestCase
  setup do
    @user = users(:luca)
    @xpto = Team.create!(name: "XPTO", slug: "xpto")
    @qwerty = Team.create!(name: "QWERTY", slug: "qwerty")
    GroupMapping.create!(external_group: "pwpush-xpto", team: @xpto, role: "admin")
  end

  test "creates a jit membership for a mapped group" do
    changed = Pwpush::Identity::GroupMappingResolver.sync!(user: @user, groups: ["pwpush-xpto"])

    assert changed
    membership = @user.memberships.find_by(team: @xpto)
    assert_equal "admin", membership.role
    assert_equal "jit", membership.source
  end

  test "falls back to the Default team as a plain member when no group matches" do
    default_team = Team.create!(name: "Default", slug: "default", default_team: true)

    Pwpush::Identity::GroupMappingResolver.sync!(user: @user, groups: ["some-unmapped-group"])

    membership = @user.memberships.find_by(team: default_team)
    assert_equal "member", membership.role
    assert_equal "jit", membership.source
  end

  test "resyncs role when the mapped role changes" do
    Pwpush::Identity::GroupMappingResolver.sync!(user: @user, groups: ["pwpush-xpto"])
    GroupMapping.find_by(external_group: "pwpush-xpto").update!(role: "auditor")

    Pwpush::Identity::GroupMappingResolver.sync!(user: @user, groups: ["pwpush-xpto"])

    assert_equal "auditor", @user.memberships.find_by(team: @xpto).role
  end

  test "removes a jit membership whose group is no longer present" do
    Pwpush::Identity::GroupMappingResolver.sync!(user: @user, groups: ["pwpush-xpto"])
    assert @user.memberships.exists?(team: @xpto)

    changed = Pwpush::Identity::GroupMappingResolver.sync!(user: @user, groups: [])

    assert changed
    assert_not @user.memberships.exists?(team: @xpto)
  end

  test "never touches a manually-granted membership, even to a team with no mapping" do
    Membership.create!(user: @user, team: @qwerty, role: "admin", source: "manual")

    changed = Pwpush::Identity::GroupMappingResolver.sync!(user: @user, groups: ["pwpush-xpto"])

    assert changed # the xpto jit membership was still created
    manual = @user.memberships.find_by(team: @qwerty)
    assert_equal "admin", manual.role
    assert_equal "manual", manual.source
  end

  test "does not touch a manual membership's role even if a group also maps to the same team" do
    GroupMapping.find_by(external_group: "pwpush-xpto").update!(role: "member")
    Membership.create!(user: @user, team: @xpto, role: "admin", source: "manual")

    changed = Pwpush::Identity::GroupMappingResolver.sync!(user: @user, groups: ["pwpush-xpto"])

    assert_not changed
    manual = @user.memberships.find_by(team: @xpto)
    assert_equal "admin", manual.role
    assert_equal "manual", manual.source
  end

  test "returns false and changes nothing when already in sync" do
    Pwpush::Identity::GroupMappingResolver.sync!(user: @user, groups: ["pwpush-xpto"])

    changed = Pwpush::Identity::GroupMappingResolver.sync!(user: @user, groups: ["pwpush-xpto"])

    assert_not changed
  end
end
