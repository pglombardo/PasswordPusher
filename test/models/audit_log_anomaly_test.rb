# frozen_string_literal: true

require "test_helper"

# AuditLog#check_for_anomalies (an after_create_commit) -- detection only, never prevention.
class AuditLogAnomalyTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @admin = users(:mr_admin)
    @push = Push.create!(kind: "text", payload: "secret", user: users(:luca))
    @canary = Push.create!(kind: "text", payload: "decoy", is_canary: true, user: @admin)
  end

  test "viewing a canary push creates a canary_triggered SecurityAlert and queues the admin mailer" do
    assert_enqueued_jobs 1, only: ActionMailer::MailDeliveryJob do
      AuditLog.create!(kind: :view, push: @canary, ip: "1.2.3.4")
    end

    alert = SecurityAlert.canary_triggered.last
    assert_equal @canary, alert.push
    assert_not alert.resolved?
  end

  test "viewing a non-canary push never creates a canary_triggered alert" do
    assert_no_difference "SecurityAlert.canary_triggered.count" do
      AuditLog.create!(kind: :view, push: @push, ip: "1.2.3.4")
    end
  end

  test "5 distinct IPs viewing the same push within the window creates exactly one multi_ip_access alert" do
    assert_difference "SecurityAlert.multi_ip_access.count", 1 do
      5.times { |i| AuditLog.create!(kind: :view, push: @push, ip: "10.0.0.#{i}") }
    end

    # A 6th distinct IP within the same window must not duplicate the still-unresolved alert.
    assert_no_difference "SecurityAlert.multi_ip_access.count" do
      AuditLog.create!(kind: :view, push: @push, ip: "10.0.0.99")
    end
  end

  test "fewer than 5 distinct IPs never triggers a multi_ip_access alert" do
    assert_no_difference "SecurityAlert.multi_ip_access.count" do
      4.times { |i| AuditLog.create!(kind: :view, push: @push, ip: "10.0.0.#{i}") }
    end
  end

  test "10 distinct pushes viewed by the same user within the window creates exactly one bulk_payload_access alert" do
    viewer = users(:luca)
    pushes = Array.new(10) { Push.create!(kind: "text", payload: "secret", user: users(:giuliana)) }

    assert_difference "SecurityAlert.bulk_payload_access.count", 1 do
      pushes.each { |p| AuditLog.create!(kind: :view, push: p, user: viewer, ip: "10.0.0.1") }
    end
  end

  test "an anonymous viewer never triggers a bulk_payload_access alert" do
    pushes = Array.new(10) { Push.create!(kind: "text", payload: "secret", user: users(:giuliana)) }

    assert_no_difference "SecurityAlert.bulk_payload_access.count" do
      pushes.each { |p| AuditLog.create!(kind: :view, push: p, ip: "10.0.0.1") }
    end
  end

  test "a non-view kind (e.g. creation) never runs anomaly checks" do
    assert_no_difference "SecurityAlert.count" do
      AuditLog.create!(kind: :creation, push: @canary, ip: "1.2.3.4")
    end
  end
end
