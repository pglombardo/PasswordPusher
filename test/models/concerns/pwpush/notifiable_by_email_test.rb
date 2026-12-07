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

  test "notify_by_email_available? follows the mail setting" do
    assert @push.notify_by_email_available?

    Settings.mail.smtp_address = nil

    assert_not @push.notify_by_email_available?
  end

  test "notify_by_email_allowed_for? is true for the owner of a saved push" do
    assert @push.notify_by_email_allowed_for?(@user)
  end

  test "notify_by_email_allowed_for? is true for any signed-in user on a new push" do
    push = Push.new(kind: "text", payload: "test", user: @user)

    assert push.notify_by_email_allowed_for?(@other_user)
  end

  test "notify_by_email_allowed_for? is false for another user, a missing user, or a disabled feature" do
    assert_not @push.notify_by_email_allowed_for?(@other_user)
    assert_not @push.notify_by_email_allowed_for?(nil)

    Settings.mail.smtp_address = nil

    assert_not @push.notify_by_email_allowed_for?(@user)
  end

  test "create does not require recipient emails" do
    push = Push.new(kind: "text", payload: "test", user: @user)

    assert push.valid?
    assert_empty push.errors[:notify_emails_to]
  end

  test "create still rejects an invalid notification locale" do
    push = new_push(emails: "test@example.com", locale: "invalid_locale")

    assert_not push.valid?
    assert_includes push.errors[:notify_emails_to_locale], "is not within the available options"
  end

  test "valid_notify_by_email? requires recipient emails and then clears that error" do
    @push.notify_emails_to_locale = "en"

    assert_not @push.valid_notify_by_email?
    assert_includes @push.errors[:notify_emails_to], "cannot be left blank"

    @push.notify_emails_to = "test@example.com"

    assert @push.valid_notify_by_email?
    assert_empty @push.errors
  end

  test "valid_notify_by_email? accepts a blank locale and rejects an unknown one" do
    @push.notify_emails_to = "test@example.com"
    @push.notify_emails_to_locale = ""

    assert @push.valid_notify_by_email?

    @push.notify_emails_to_locale = "invalid_locale"

    assert_not @push.valid_notify_by_email?
    assert_includes @push.errors[:notify_emails_to_locale], "is not within the available options"
  end

  test "valid_notify_by_email? rejects a badly formed recipient list" do
    @push.notify_emails_to = "not-an-email"

    assert_not @push.valid_notify_by_email?
    assert @push.errors[:notify_emails_to].any? { |message| message.include?("invalid email") }
  end

  test "valid_notify_by_email? rejects recipients on an anonymous push" do
    push = new_push(emails: "test@example.com", locale: "en", user: nil)

    assert_not push.valid_notify_by_email?
    assert_includes push.errors[:notify_emails_to], "are not allowed for pushes created by anonymous users"
    assert_includes push.errors[:notify_emails_to_locale], "is not allowed for pushes created by anonymous users"
  end

  test "valid_notify_by_email? rejects recipients when the owner reached the daily limit" do
    @push.notify_emails_to = "test@example.com"
    @push.user.stub(:email_limit_reached?, true) do
      assert_not @push.valid_notify_by_email?
    end

    assert_includes @push.errors[:base], "The maximum number of emails has been reached for today"
  end

  test "valid_notify_by_email? rejects recipients when the feature is disabled" do
    Settings.mail.smtp_address = nil
    @push.notify_emails_to = "test@example.com"
    @push.notify_emails_to_locale = "fr"

    assert_not @push.valid_notify_by_email?
    assert_includes @push.errors[:notify_emails_to], "are not available"
    assert_includes @push.errors[:notify_emails_to_locale], "is not available"
    assert_includes @push.errors[:base], "Notify by email feature is not enabled"
  end

  test "valid_notify_by_email? runs the host custom validation when the feature is enabled" do
    push = Push.create!(kind: "text", payload: "secret", user: @user)
    push.expire!
    push.notify_emails_to = "test@example.com"
    push.notify_emails_to_locale = "en"

    assert_not push.valid_notify_by_email?
    assert_includes push.errors[:notify_emails_to], "are not available for expired pushes"
    assert_includes push.errors[:notify_emails_to_locale], "is not available for expired pushes"
  end

  test "valid_notify_by_email? allows up to five recipients and rejects a sixth" do
    push = new_push(emails: emails(5))
    assert push.valid_notify_by_email?

    push.notify_emails_to = emails(6)

    assert_not push.valid_notify_by_email?
    assert_includes push.errors[:notify_emails_to], "contains more than 5 email(s)"
  end

  test "valid_notify_by_email? counts recipients already sent for this push" do
    assert_equal 1, @push.notify_by_emails.sum(&:recipients_count)

    @push.notify_emails_to = emails(4)
    assert @push.valid_notify_by_email?

    @push.notify_emails_to = emails(5)

    assert_not @push.valid_notify_by_email?
    assert_includes @push.errors[:base], "You can notify up to 5 email(s) and you have already sent emails to 1 recipients"
  end

  test "valid_notify_by_email? skips the per-push cap when asked" do
    @push.notify_emails_to = emails(5)
    @push.notify_by_email_skip_limit_validation = true

    assert @push.valid_notify_by_email?
  end

  test "an existing push can be saved until a notification field changes" do
    push = Push.create!(kind: "text", payload: "secret", user: @user)

    assert push.valid?

    push.notify_emails_to = "second@example.com"
    assert_not push.valid?
    assert_includes push.errors[:notify_emails_to], "cannot be updated"

    push.restore_notify_emails_to!
    push.notify_emails_to_locale = "fr"

    assert_not push.valid?
    assert_includes push.errors[:notify_emails_to_locale], "cannot be updated"
  end

  test "notify_by_emails comes from creation_email_send audit logs" do
    assert @push.notify_by_emails_audit_logs.exists?
    assert @push.notify_by_emails_audit_logs.all?(&:creation_email_send?)
    assert_equal 1, @push.notify_by_emails.count
    assert_instance_of NotifyByEmail, @push.notify_by_emails.first
  end

  test "human attribute names for the notification fields" do
    assert_equal "Recipient emails", Push.human_attribute_name(:notify_emails_to)
    assert_equal "Notification language", Push.human_attribute_name(:notify_emails_to_locale)
    assert_equal "Url token", Push.human_attribute_name(:url_token)
  end

  private

  def new_push(emails:, locale: "en", user: @user)
    push = Push.new(kind: "text", payload: "test", user: user)
    push.notify_emails_to = emails
    push.notify_emails_to_locale = locale
    push
  end

  def emails(count)
    Array.new(count) { |index| "user#{index}@example.com" }.join(",")
  end
end
