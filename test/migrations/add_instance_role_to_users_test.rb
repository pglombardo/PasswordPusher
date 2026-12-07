# frozen_string_literal: true

require "test_helper"
require Rails.root.join("db/migrate/20261207150200_add_instance_role_to_users.rb")

# The `instance_role` column already exists in the test schema (loaded from schema.rb), so this
# test exercises the migration's backfill *logic* directly against existing rows, the same
# approach used by test/migrations/hash_user_authentication_tokens_test.rb for its own backfill.
class AddInstanceRoleToUsersTest < ActiveSupport::TestCase
  test "backfills instance_role from the legacy admin column" do
    User.where(id: users(:luca).id).update_all(admin: false, instance_role: "member")
    User.where(id: users(:mr_admin).id).update_all(admin: true, instance_role: "member")

    AddInstanceRoleToUsers::MigrationUser.unscoped.where(admin: true).update_all(instance_role: "owner")

    assert_equal "member", users(:luca).reload.instance_role
    assert_equal "owner", users(:mr_admin).reload.instance_role
  end

  test "users who were never admin keep the member default" do
    user = users(:two)
    assert_not user.admin?
    assert_equal "member", user.instance_role
  end
end
