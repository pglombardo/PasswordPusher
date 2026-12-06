require "test_helper"
require "open3"

# These tests verify that Devise mailer templates render without errors.
# They require the User model to have :recoverable, :confirmable, and :lockable
# modules loaded (controlled by Settings.enable_user_account_emails).
#
# The modules are chosen when the User model loads, so they can't be switched on
# inside a normal test run. When they are off, a single test re-runs this file in a
# child process with them on:
#
#   PWP__ENABLE_USER_ACCOUNT_EMAILS=true bin/rails test test/mailers/devise_mailer_test.rb
class DeviseMailerTest < ActionMailer::TestCase
  EMAILS_ENABLED = User.respond_to?(:send_reset_password_instructions)

  if EMAILS_ENABLED
    setup do
      # No sender is configured in test; Devise mail needs a From address to deliver.
      @original_mailer_sender = Devise.mailer_sender
      Devise.mailer_sender = "test@example.org"
    end

    teardown do
      Devise.mailer_sender = @original_mailer_sender
    end

    test "reset_password_instructions renders without error" do
      user = users(:one)
      token = user.send_reset_password_instructions

      email = Devise::Mailer.reset_password_instructions(user, token)

      assert_emails 1 do
        email.deliver_now
      end

      assert_equal [user.email], email.to
      assert_match(/Reset password instructions/i, email.subject)
      assert_match(/change your password/i, email.body.to_s)
    end

    test "confirmation_instructions renders without error" do
      user = User.create!(email: "newuser@example.org", password: "password12345")
      token = user.send_confirmation_instructions

      email = Devise::Mailer.confirmation_instructions(user, token)

      assert_emails 1 do
        email.deliver_now
      end

      assert_equal [user.email], email.to
      assert_match(/Confirmation instructions/i, email.subject)
      assert_match(/confirm your account/i, email.body.to_s)
    end

    test "email_changed renders without error for unconfirmed email" do
      user = users(:one)
      user.unconfirmed_email = "newemail@example.org"
      user.send_confirmation_instructions

      email = Devise::Mailer.email_changed(user)

      assert_emails 1 do
        email.deliver_now
      end

      assert_equal [user.email], email.to
      assert_match(/Email Changed/i, email.subject)
      assert_match(/is being changed to/i, email.body.to_s)
    end

    test "email_changed renders without error for confirmed email" do
      user = users(:one)
      user.skip_reconfirmation!
      user.update!(email: "changed@example.org")

      email = Devise::Mailer.email_changed(user)

      assert_emails 1 do
        email.deliver_now
      end

      assert_equal ["changed@example.org"], email.to
      assert_match(/Email Changed/i, email.subject)
      assert_match(/has been changed to/i, email.body.to_s)
    end

    test "password_change renders without error" do
      user = users(:one)

      email = Devise::Mailer.password_change(user)

      assert_emails 1 do
        email.deliver_now
      end

      assert_equal [user.email], email.to
      assert_match(/Password Changed/i, email.subject)
      assert_match(/password has been changed/i, email.body.to_s)
    end

    test "unlock_instructions renders without error" do
      user = users(:one)
      token = user.send_unlock_instructions

      email = Devise::Mailer.unlock_instructions(user, token)

      assert_emails 1 do
        email.deliver_now
      end

      assert_equal [user.email], email.to
      assert_match(/Unlock instructions/i, email.subject)
      assert_match(/account has been locked/i, email.body.to_s)
    end
  else
    test "devise mailer templates render with user account emails enabled" do
      output, status = Open3.capture2e(
        {"PWP__ENABLE_USER_ACCOUNT_EMAILS" => "true"},
        "bin/rails", "test", __FILE__,
        chdir: Rails.root.to_s
      )

      assert status.success?, output
      assert_match(/6 runs, \d+ assertions, 0 failures, 0 errors, 0 skips/, output)
    end
  end
end
