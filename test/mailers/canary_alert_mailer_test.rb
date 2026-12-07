# frozen_string_literal: true

require "test_helper"

class CanaryAlertMailerTest < ActionMailer::TestCase
  setup do
    @admin = users(:mr_admin)
    @push = Push.create!(kind: "text", payload: "decoy", is_canary: true, user: @admin, name: "AWS keys (decoy)")
    @audit_log = AuditLog.new(kind: :view, push: @push, ip: "1.2.3.4")
  end

  test "triggered sends to every instance admin" do
    mail = CanaryAlertMailer.with(push: @push, audit_log: @audit_log).triggered
    assert_equal [@admin.email], mail.to
  end

  test "triggered includes the canary's name and the viewer's IP" do
    mail = CanaryAlertMailer.with(push: @push, audit_log: @audit_log).triggered
    assert_includes mail.html_part.body.decoded, "AWS keys (decoy)"
    assert_includes mail.html_part.body.decoded, "1.2.3.4"
  end

  test "triggered sends nothing when there are no admins" do
    # `admin` is attr_readonly -- a bulk update_all bypasses that to simulate no admins existing.
    User.update_all(admin: false)
    mail = CanaryAlertMailer.with(push: @push, audit_log: @audit_log).triggered
    assert_emails 0 do
      mail.deliver_now
    end
  end
end
