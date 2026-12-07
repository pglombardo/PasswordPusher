# frozen_string_literal: true

require "test_helper"

class RotationReminderMailerTest < ActionMailer::TestCase
  setup do
    @creator = users(:luca)
    @team = Team.create!(name: "XPTO", slug: "xpto")
    @team.create_push_policy!(rotation_reminder_days: 30)
    @push = Push.create!(kind: "text", payload: "secret", user: @creator, team: @team, name: "DB password")
  end

  test "remind sends to the push's creator" do
    mail = RotationReminderMailer.with(push: @push).remind
    assert_equal [@creator.email], mail.to
  end

  test "remind mentions the push's name and the policy's reminder window" do
    mail = RotationReminderMailer.with(push: @push).remind
    assert_includes mail.html_part.body.decoded, "DB password"
    assert_includes mail.html_part.body.decoded, "30 day"
  end

  test "remind sends nothing for an anonymous push" do
    @push.update_column(:user_id, nil)
    mail = RotationReminderMailer.with(push: @push).remind
    assert_emails 0 do
      mail.deliver_now
    end
  end
end
