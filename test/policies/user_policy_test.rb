# frozen_string_literal: true

require "test_helper"

class UserPolicyTest < ActiveSupport::TestCase
  test "only an owner can promote or revoke, and never themselves" do
    owner = users(:mr_admin)
    other = users(:two)

    assert UserPolicy.new(owner, other).promote?
    assert UserPolicy.new(owner, other).revoke?
    assert_not UserPolicy.new(owner, owner).revoke?
  end

  test "a non-owner admin cannot promote or revoke anyone" do
    admin = users(:two)
    admin.update!(instance_role: "admin")
    other = users(:one)

    assert_not UserPolicy.new(admin, other).promote?
    assert_not UserPolicy.new(admin, other).revoke?
  end

  test "any admin (owner or admin tier) can see the user index and destroy other users" do
    admin = users(:two)
    admin.update!(instance_role: "admin")
    other = users(:one)

    assert UserPolicy.new(admin, other).index?
    assert UserPolicy.new(admin, other).destroy?
    assert_not UserPolicy.new(admin, admin).destroy?
  end

  test "a plain member cannot see the user index or manage other users" do
    member = users(:one)
    other = users(:two)

    assert_not UserPolicy.new(member, other).index?
    assert_not UserPolicy.new(member, other).promote?
    assert_not UserPolicy.new(member, other).destroy?
  end
end
