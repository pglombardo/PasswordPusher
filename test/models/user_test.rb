# frozen_string_literal: true

require "test_helper"

class UserTest < ActiveSupport::TestCase
  include Devise::Test::IntegrationHelpers

  setup do
    @luca = users(:luca)
    travel_to Time.current.beginning_of_day + 6.hours
  end

  teardown do
    travel_back
  end

  test "should have pushes" do
    Push.create(
      kind: "text",
      user: @luca,
      payload: "testpw"
    )

    assert_equal 1, @luca.pushes.count
  end

  test "can be admin" do
    assert_not @luca.admin?

    # admin? now reads instance_role (SPEC-0001 §5); admin itself is attr_readonly and set here
    # only for parity with the dual-write done by Admin::UsersController#promote.
    ActiveRecord::Base.connection.exec_update(
      "UPDATE users SET admin = ?, instance_role = ? WHERE id = ?",
      "Update User Admin Status",
      [true, "owner", @luca.id]
    )

    @luca.reload
    assert @luca.admin?
    assert @luca.owner?
  end

  test "owner? is false for the admin instance role" do
    @luca.update!(instance_role: "admin")

    assert @luca.admin?
    assert_not @luca.owner?
  end

  test "email_limit_reached? returns true when email_sent_count is greater than or equal to daily limit" do
    Settings.notify_by_email.daily_limit = 100
    @luca.update(email_sent_count: 100, email_sent_count_reset_at: Time.current)

    assert @luca.email_limit_reached?
  ensure
    Settings.reload!
  end

  test "email_limit_reached? returns false when email_sent_count is less than daily limit" do
    Settings.notify_by_email.daily_limit = 100
    @luca.update(email_sent_count: 99, email_sent_count_reset_at: Time.current)

    refute @luca.email_limit_reached?
  ensure
    Settings.reload!
  end

  test "email_limit_reached? returns false when email_sent_count_reset_at is before the beginning of the day" do
    @luca.update(email_sent_count: 500, email_sent_count_reset_at: 2.day.ago)

    refute @luca.email_limit_reached?
  end

  test "email_limit_reached? counts a reset_at exactly at beginning_of_day as today (no fail-open at midnight)" do
    Settings.notify_by_email.daily_limit = 10
    @luca.update(email_sent_count: 10, email_sent_count_reset_at: Time.current.beginning_of_day)

    assert @luca.email_limit_reached?
  ensure
    Settings.reload!
  end

  test "email_limit_reached? returns false when daily_limit is nil (unlimited)" do
    Settings.notify_by_email.daily_limit = nil
    @luca.update(email_sent_count: 10_000, email_sent_count_reset_at: Time.current)

    refute @luca.email_limit_reached?
  ensure
    Settings.reload!
  end

  test "email_limit_reached? returns true when daily_limit is 0 (feature disabled)" do
    Settings.notify_by_email.daily_limit = 0
    @luca.update(email_sent_count: 0, email_sent_count_reset_at: Time.current)

    assert @luca.email_limit_reached?
  ensure
    Settings.reload!
  end

  test "deactivated_at blocks active_for_authentication? regardless of :lockable being enabled" do
    assert @luca.active_for_authentication?
    assert_not @luca.deactivated?

    @luca.update!(deactivated_at: Time.current)
    assert @luca.deactivated?
    assert_not @luca.active_for_authentication?
    assert_equal :deactivated, @luca.inactive_message

    @luca.update!(deactivated_at: nil)
    assert @luca.active_for_authentication?
  end
end
