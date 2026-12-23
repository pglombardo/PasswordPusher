# frozen_string_literal: true

require "test_helper"

class EmailChallengeTest < ActiveSupport::TestCase
  include ActiveSupport::Testing::TimeHelpers

  setup do
    Settings.mail.smtp_address = "smtp.example.com"
    @user = users(:one)
    @push = Push.create!(
      kind: "text",
      payload: "secret",
      user: @user,
      notify_emails_to: "Ada@Example.com",
      authenticated_recipients: true
    )
  end

  teardown do
    Settings.reload!
  end

  test "issue stores a digest and returns a six digit code" do
    challenge, code = EmailChallenge.issue!(challengable: @push, email: "ada@example.com")

    assert_equal "ada@example.com", challenge.email
    assert_match(/\A\d{6}\z/, code)
    assert_not_equal code, challenge.code_digest
    assert_not_equal "ada@example.com", challenge.email_ciphertext
  end

  test "a new code invalidates the previous unused code" do
    first, first_code = EmailChallenge.issue!(challengable: @push, email: "ada@example.com")
    _second, second_code = EmailChallenge.issue!(challengable: @push, email: "ada@example.com")

    assert_not first.reload.verify!(first_code)
    assert_not_equal first_code, second_code
  end

  test "a code can be used once" do
    challenge, code = EmailChallenge.issue!(challengable: @push, email: "ada@example.com")

    assert challenge.verify!(code)
    assert_not challenge.verify!(code)
  end

  test "five failures lock the code" do
    challenge, code = EmailChallenge.stub(:generate_code, "123456") do
      EmailChallenge.issue!(challengable: @push, email: "ada@example.com")
    end

    5.times { assert_not challenge.verify!("000000") }

    assert_not challenge.reload.verify!(code)
  end

  test "an expired code fails" do
    challenge, code = EmailChallenge.issue!(challengable: @push, email: "ada@example.com")

    travel 16.minutes do
      assert_not challenge.verify!(code)
    end
  end

  test "allowlist matching is case insensitive" do
    assert @push.recipient_email_allowed?("ada@example.com")
    assert_not @push.recipient_email_allowed?("other@example.com")
  end

  test "the flag requires recipient emails" do
    push = Push.new(kind: "text", payload: "secret", user: @user, authenticated_recipients: true)

    assert_not push.save
    assert_includes push.errors[:authenticated_recipients], "requires recipient emails"
  end

  test "the flag cannot change after create" do
    assert_not @push.update(authenticated_recipients: false)
    assert_includes @push.errors[:authenticated_recipients], "cannot be updated"
  end

  test "an explicit flag is rejected when the feature is disabled" do
    Settings.authenticated_recipients.enabled = false
    push = Push.new(
      kind: "text",
      payload: "secret",
      user: @user,
      notify_emails_to: "ada@example.com",
      authenticated_recipients: true
    )

    assert_not push.save
    assert_includes push.errors[:authenticated_recipients], "cannot be used when authenticated recipients feature is not available"
  end

  test "anonymous pushes cannot store the flag" do
    push = Push.new(
      kind: "text",
      payload: "secret",
      notify_emails_to: "ada@example.com",
      authenticated_recipients: true
    )

    assert_not push.save
    assert_includes push.errors[:authenticated_recipients], "is not allowed for pushes created by anonymous users"
  end
end
