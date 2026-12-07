# frozen_string_literal: true

require "test_helper"

class RotationReminderJobTest < ActiveJob::TestCase
  include ActionMailer::TestHelper

  setup do
    @creator = users(:luca)
    @team = Team.create!(name: "XPTO", slug: "xpto")
    @team.create_push_policy!(rotation_reminder_days: 30)
  end

  test "reminds once for a push past its team's reminder window" do
    push = Push.create!(kind: "text", payload: "secret", user: @creator, team: @team)
    push.update_column(:created_at, 31.days.ago)

    assert_emails 1 do
      RotationReminderJob.perform_now
    end

    assert_not_nil push.reload.rotation_reminder_sent_at
  end

  test "does not remind before the window has passed" do
    push = Push.create!(kind: "text", payload: "secret", user: @creator, team: @team)
    push.update_column(:created_at, 5.days.ago)

    assert_no_emails do
      RotationReminderJob.perform_now
    end

    assert_nil push.reload.rotation_reminder_sent_at
  end

  test "never reminds twice for the same push" do
    push = Push.create!(kind: "text", payload: "secret", user: @creator, team: @team)
    push.update_columns(created_at: 31.days.ago, rotation_reminder_sent_at: 1.day.ago)

    assert_no_emails do
      RotationReminderJob.perform_now
    end
  end

  test "never reminds for an expired push" do
    push = Push.create!(kind: "text", payload: "secret", user: @creator, team: @team)
    push.update_columns(created_at: 31.days.ago, expired: true)

    assert_no_emails do
      RotationReminderJob.perform_now
    end
  end

  test "never reminds for a push with no team, or a team with no reminder policy" do
    teamless = Push.create!(kind: "text", payload: "secret", user: @creator)
    teamless.update_column(:created_at, 31.days.ago)

    other_team = Team.create!(name: "No Reminder Team", slug: "no-reminder")
    other_team.create_push_policy!(rotation_reminder_days: nil)
    unpoliced = Push.create!(kind: "text", payload: "secret", user: @creator, team: other_team)
    unpoliced.update_column(:created_at, 31.days.ago)

    assert_no_emails do
      RotationReminderJob.perform_now
    end
  end
end
