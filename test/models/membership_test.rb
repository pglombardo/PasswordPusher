# frozen_string_literal: true

require "test_helper"

class MembershipTest < ActiveSupport::TestCase
  setup do
    @team = Team.create!(name: "XPTO", slug: "xpto")
    @user = users(:luca)
  end

  test "role must be one of member, admin or auditor" do
    membership = Membership.new(user: @user, team: @team, role: "owner")
    assert_not membership.valid?
    assert_includes membership.errors[:role], "is not within the available options"

    membership.role = "admin"
    assert membership.valid?
  end

  test "defaults to the member role" do
    membership = Membership.create!(user: @user, team: @team)
    assert_equal "member", membership.role
  end

  test "a user can only have one membership per team" do
    Membership.create!(user: @user, team: @team, role: "member")
    duplicate = Membership.new(user: @user, team: @team, role: "admin")

    assert_not duplicate.valid?
    assert_includes duplicate.errors[:user_id], "has already been taken"
  end

  test "the same user can belong to more than one team" do
    other_team = Team.create!(name: "QWERTY", slug: "qwerty")
    Membership.create!(user: @user, team: @team, role: "member")

    assert Membership.new(user: @user, team: other_team, role: "member").valid?
  end

  test "source must be manual, jit or scim" do
    membership = Membership.new(user: @user, team: @team, role: "member", source: "not-a-real-source")
    assert_not membership.valid?
    assert_includes membership.errors[:source], "is not within the available options"

    %w[manual jit scim].each do |source|
      membership.source = source
      assert membership.valid?, "expected source #{source.inspect} to be valid"
    end
  end
end
