# frozen_string_literal: true

require "test_helper"

class PasswordTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  test "should create password with name" do
    password = Push.new(
      kind: "text",
      payload: "test_payload",
      name: "Test Password"
    )
    assert password.save
    assert_equal "Test Password", password.name
  end

  test "should save password without name" do
    password = Push.new(
      kind: "text",
      payload: "test_payload"
    )
    assert password.save
    assert_equal "", password.name
  end

  test "should include name in json representation when owner is true" do
    password = Push.new(
      kind: "text",
      payload: "test_payload",
      name: "Test Password",
      expire_after_days: 7,
      expire_after_views: 10
    )
    assert password.save

    json = JSON.parse(password.to_json({owner: true}))
    assert_equal "Test Password", json["name"]
  end

  test "should not include name in json representation when owner is false" do
    password = Push.new(
      kind: "text",
      payload: "test_payload",
      name: "Test Password",
      expire_after_days: 7,
      expire_after_views: 10
    )
    assert password.save

    json = JSON.parse(password.to_json({}))
    assert_not json.key?("name")
  end

  test "should save password if notify_emails_to and notify_emails_to_locale are set and user is defined" do
    Settings.mail.smtp_address = "smtp.example.com"
    user = users(:giuliana)

    password = Push.new(
      kind: "text",
      payload: "test_payload",
      notify_emails_to: "test@example.com",
      notify_emails_to_locale: "fr",
      user: user
    )

    assert password.valid?
  ensure
    Settings.reload!
  end

  test "should reject more than 5 emails in notify_emails_to for pushes" do
    emails = 6.times.map { |i| "u#{i}@example.com" }.join(", ")
    password = Push.new(
      kind: "text",
      payload: "test_payload",
      notify_emails_to: emails
    )

    assert_not password.valid?
    assert password.errors[:notify_emails_to].any? { |m| m.include?("5") || m.include?("at most") }
  end

  test "should reject invalid notify_emails_to_locale for pushes" do
    password = Push.new(
      kind: "text",
      payload: "test_payload",
      notify_emails_to: "test@example.com",
      notify_emails_to_locale: "zz"
    )

    assert_not password.valid?
    assert password.errors[:notify_emails_to_locale].present?
    assert_includes password.errors[:notify_emails_to_locale], "is not within the available options"
  end
end
