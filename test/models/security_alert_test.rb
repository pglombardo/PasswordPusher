# frozen_string_literal: true

require "test_helper"

class SecurityAlertTest < ActiveSupport::TestCase
  test "should have valid kinds" do
    [:multi_ip_access, :bulk_payload_access, :canary_triggered].each do |kind|
      assert SecurityAlert.new(kind: kind).valid?, "#{kind} should be a valid kind"
    end
  end

  test "should not accept an invalid kind" do
    alert = SecurityAlert.new(kind: :invalid_kind)
    assert_not alert.valid?
  end

  test "push and user are both optional" do
    alert = SecurityAlert.new(kind: :multi_ip_access)
    assert alert.valid?
  end

  test "unresolved scope excludes resolved alerts" do
    unresolved = SecurityAlert.create!(kind: :multi_ip_access)
    resolved = SecurityAlert.create!(kind: :multi_ip_access, resolved_at: Time.current)

    assert_includes SecurityAlert.unresolved, unresolved
    assert_not_includes SecurityAlert.unresolved, resolved
  end

  test "resolve! sets resolved_at" do
    alert = SecurityAlert.create!(kind: :canary_triggered)
    assert_not alert.resolved?

    alert.resolve!

    assert alert.resolved?
    assert_not_nil alert.resolved_at
  end
end
