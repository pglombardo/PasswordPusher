# frozen_string_literal: true

require "test_helper"

class Pwpush::NotifiableByEmailTest < ActiveSupport::TestCase
  setup do
    Settings.mail.smtp_address = "smtp.example.com"

    @push = pushes(:test_push)
    @user = @push.user
    @other_user = users(:luca)
  end

  teardown do
    Settings.reload!
  end

  test "notify_by_email_allowed_for? requires the feature and a signed-in user" do
    assert_not @push.notify_by_email_allowed_for?(nil)

    Settings.stub(:notify_by_email_available?, false) do
      assert_not @push.notify_by_email_allowed_for?(@user)
    end
  end

  test "notify_by_email_allowed_for? allows any signed-in user on a new push" do
    push = new_push(user: @user)

    assert push.notify_by_email_allowed_for?(@other_user)
  end

  test "notify_by_email_allowed_for? allows only the owner of a saved push" do
    assert @push.notify_by_email_allowed_for?(@user)
    assert_not @push.notify_by_email_allowed_for?(@other_user)
  end

  test "create allows a push with no recipient emails" do
    push = new_push(emails: nil, locale: nil)

    assert push.valid?
    assert_empty push.errors[:notify_emails_to]
  end

  test "create runs the email field checks" do
    push = new_push(emails: "not-an-email")

    assert_not push.valid?
    assert_includes push.errors[:notify_emails_to], "contains invalid email(s)"
  end

  test "a blank notification language is allowed" do
    push = new_push(locale: nil)

    assert push.valid?
  end

  test "an unknown notification language is rejected even without emails" do
    push = new_push(emails: nil, locale: "zz")

    assert_not push.valid?
    assert_includes push.errors[:notify_emails_to_locale], "is not within the available options"
  end

  test "blank recipient emails skip the checks that need an address list" do
    push = new_push(emails: nil, locale: "en", user: nil)

    assert push.valid?
    assert_empty push.errors[:notify_emails_to]
  end

  test "anonymous users cannot set recipient emails" do
    push = new_push(user: nil)

    assert_not push.valid?
    assert_includes push.errors[:notify_emails_to], "are not allowed for pushes created by anonymous users"
    assert_includes push.errors[:notify_emails_to_locale], "is not allowed for pushes created by anonymous users"
  end

  test "a user who has reached the daily email cap cannot notify" do
    Settings.notify_by_email.daily_limit = 1
    @user.update!(email_sent_count: 1, email_sent_count_reset_at: Time.current)
    push = new_push

    assert_not push.valid?
    assert_includes push.errors[:base], "The maximum number of emails has been reached for today"
  end

  test "recipient emails are rejected when notify by email is disabled" do
    Settings.mail.smtp_address = nil
    push = new_push

    assert_not push.valid?
    assert_includes push.errors[:notify_emails_to], "are not available"
    assert_includes push.errors[:notify_emails_to_locale], "is not available"
    assert_includes push.errors[:base], "Notify by email feature is not enabled"
  end

  test "custom email validations run when the feature is available" do
    push = new_push
    push.expired = true

    assert_not push.valid?
    assert_includes push.errors[:notify_emails_to], "are not available for expired pushes"
  end

  test "update rejects a change to notify_emails_to" do
    @push.notify_emails_to = "someone@example.com"

    assert_not @push.valid?
    assert_includes @push.errors[:notify_emails_to], "cannot be updated"
  end

  test "update rejects a change to notify_emails_to_locale" do
    @push.notify_emails_to_locale = "fr"

    assert_not @push.valid?
    assert_includes @push.errors[:notify_emails_to_locale], "cannot be updated"
  end

  test "valid_notify_by_email? returns the result of the validations" do
    @push.notify_emails_to = "someone@example.com"
    @push.notify_emails_to_locale = "en"
    assert @push.valid_notify_by_email?

    @push.notify_emails_to = "invalid-email-address.com"
    @push.notify_emails_to_locale = "zzz"
    assert_not @push.valid_notify_by_email?
    assert_includes @push.errors[:notify_emails_to], "contains invalid email(s)"
    assert_includes @push.errors[:notify_emails_to_locale], "is not within the available options"
  end

  test "new recipients cannot exceed the remaining notify-by-email slots" do
    # test_push already has one sent recipient, so five more is over the cap of five.
    @push.notify_emails_to = generate_emails(5)
    @push.notify_emails_to_locale = "en"

    assert_not @push.valid_notify_by_email?
    assert_includes @push.errors[:base],
      "You can notify up to 5 email(s) and you have already sent emails to 1 recipients"
  end

  test "notify_by_email_skip_limit_validation skips the remaining-slots check" do
    Settings.notify_by_email.daily_limit = 1
    @push.user.update!(email_sent_count: 1, email_sent_count_reset_at: Time.current)
    @push.notify_emails_to = generate_emails(5)
    @push.notify_by_email_skip_limit_validation = true

    assert @push.valid_notify_by_email?
  end

  test "notify_by_email_skip_limit_validation skips the daily limit check" do
    Settings.notify_by_email.daily_limit = 1
    @push.user.update!(email_sent_count: 1, email_sent_count_reset_at: Time.current)
    @push.notify_emails_to = generate_emails(5)
    @push.notify_by_email_skip_limit_validation = true

    assert @push.valid_notify_by_email?
  end

  private

  def new_push(emails: generate_emails(1), locale: "en", user: @user)
    push = Push.new(kind: "text", payload: "test", user: user)
    push.notify_emails_to = emails
    push.notify_emails_to_locale = locale
    push
  end

  def generate_emails(count)
    Array.new(count) { |index| "user#{index}@example.com" }.join(",")
  end
end
