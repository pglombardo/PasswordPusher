# frozen_string_literal: true

require "test_helper"

class PushesControllerTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper
  include Devise::Test::IntegrationHelpers

  setup do
    Settings.mail.smtp_address = "smtp.example.com"

    @push = pushes(:test_push)
    @user = @push.user
    sign_in @user
  end

  teardown do
    Settings.reload!
    Rails.application.reload_routes!
  end

  # new
  test "recipient field stays visible and email the link is hidden when notify by email is disabled" do
    Settings.notify_by_email.enabled = false
    Rails.application.reload_routes!

    get new_push_path

    assert_response :success
    assert_select "input[name=?]", "push[notify_emails_to]", count: 1
    assert_select "label", text: "Recipients"
    assert_select "#push_notify_recipients", count: 0
    assert_select "label", text: "Email the link", count: 0
    assert_select "div.col-12 #push_authenticated_recipients"
    assert_select "label", text: "Verify before viewing"
  end

  test "daily email limit disables email the link and keeps recipient fields" do
    Settings.notify_by_email.enabled = true
    Settings.notify_by_email.daily_limit = 1
    @user.update!(email_sent_count: 1, email_sent_count_reset_at: Time.current)

    get new_push_path

    assert_response :success
    assert_select "input[name=?]", "push[notify_emails_to]", count: 1
    assert_select "input[type=hidden][name=?][value=?]", "push[notify_recipients]", "0"
    assert_select "input[type=checkbox][name=?][disabled]", "push[notify_recipients]"
    assert_select "input[type=checkbox][name=?][checked]", "push[notify_recipients]", count: 0
    assert_select "input[name=?][data-knobs-target=?]", "push[notify_recipients]", "notifyRecipientsCheckbox", count: 0
    assert_select "input[type=checkbox][name=?]", "push[authenticated_recipients]", count: 1
    assert_select "div.col-md-6 #push_notify_recipients"
    assert_select "div.col-md-6 #push_authenticated_recipients"
    assert_match "You have reached the maximum number of emails you can send today.", response.body
  end

  test "a single recipient option spans the row" do
    Settings.notify_by_email.enabled = false
    Settings.authenticated_recipients.enabled = true

    get new_push_path

    assert_response :success
    assert_select "div.col-12 #push_authenticated_recipients"
    assert_select "div.col-md-6 #push_authenticated_recipients", count: 0
    assert_select "#push_notify_recipients", count: 0
  end

  test "create stores recipients when the daily email limit is reached and email the link is off" do
    Settings.notify_by_email.enabled = true
    Settings.notify_by_email.daily_limit = 1
    @user.update!(email_sent_count: 1, email_sent_count_reset_at: Time.current)

    assert_no_enqueued_jobs only: SendNotifyByEmailJob do
      post pushes_path, params: {
        push: {
          kind: "text",
          payload: "secret",
          notify_emails_to: "ada@example.com",
          notify_recipients: "0",
          authenticated_recipients: "1"
        }
      }
      assert_response :redirect
    end

    push = Push.order(:id).last
    assert_equal "ada@example.com", push.notify_emails_to
    assert_not push.notify_recipients
    assert push.authenticated_recipients
  end

  test "notify_emails_to field is shown when mail service is configured and user is signed in" do
    get new_push_path

    assert_response :success
    assert_select "input[name=?]", "push[notify_emails_to]", count: 1
    assert_select "label", text: "Recipients"
    assert_select "label", text: "Email the link"
    assert_select "input[type=checkbox][name=?][data-knobs-target=?][x-default=?]", "push[notify_recipients]", "notifyRecipientsCheckbox", "true"
    assert_select "input[type=checkbox][name=?][checked]", "push[notify_recipients]", count: 0
    assert_select "label", text: "Verify before viewing"
    assert_select "input[name=?][data-knobs-target=?][x-default=?]", "push[authenticated_recipients]", "authenticatedRecipientsCheckbox", "false"
    assert_select "input[name=?][checked]", "push[authenticated_recipients]", count: 0
  end

  test "recipient fields are hidden when mail is not configured" do
    Settings.mail.smtp_address = nil

    get new_push_path

    assert_response :success
    assert_select "input[name=?]", "push[notify_emails_to]", count: 0
    assert_select "input[name=?]", "push[notify_emails_to_locale]", count: 0
    assert_select "label", text: "Recipients", count: 0
    assert_select "#push_notify_recipients", count: 0
    assert_select "#push_authenticated_recipients", count: 0
  end

  test "recipient fields are hidden when notify by email and verify before viewing are unavailable" do
    Settings.notify_by_email.enabled = false
    Settings.authenticated_recipients.enabled = false
    Rails.application.reload_routes!

    get new_push_path

    assert_response :success
    assert_select "input[name=?]", "push[notify_emails_to]", count: 0
    assert_select "input[name=?]", "push[notify_emails_to_locale]", count: 0
    assert_select "label", text: "Recipients", count: 0
    assert_select "#push_notify_recipients", count: 0
    assert_select "#push_authenticated_recipients", count: 0
  end

  test "notify_emails_to fields are not shown when user is not signed in" do
    sign_out @user
    get new_push_path

    assert_response :success
    assert_select "input[name=?]", "push[notify_emails_to]", count: 0
  end

  # create
  test "create enqueues SendNotifyByEmailJob when user is signed in and params present" do
    job = assert_enqueued_with(job: SendNotifyByEmailJob) do
      post pushes_path, params: {
        push: {
          kind: "text",
          payload: "secret",
          notify_emails_to: "recipient@example.com",
          notify_emails_to_locale: "fr"
        }
      }

      assert_response :redirect
    end

    push_url_token = response.redirect_url.match(/\/p\/(.*)\/preview/)[1]
    push = Push.find_by(url_token: push_url_token)

    notify_by_email = NotifyByEmail.find(job.arguments.first)

    assert_equal "recipient@example.com", notify_by_email.recipients
    assert_equal "fr", notify_by_email.locale
    assert_equal push, notify_by_email.push
  end

  test "failed create keeps verify-before-viewing checked" do
    post pushes_path, params: {
      push: {
        kind: "text",
        payload: "secret",
        notify_emails_to: "",
        authenticated_recipients: "1"
      }
    }

    assert_response :unprocessable_content
    assert_select "input#push_authenticated_recipients.is-invalid[checked][data-knobs-target=?][x-default=?]", "authenticatedRecipientsCheckbox", "false"
  end

  test "create stores recipients without sending the link when email the link is unchecked" do
    assert_no_enqueued_jobs only: SendNotifyByEmailJob do
      post pushes_path, params: {
        push: {
          kind: "text",
          payload: "secret",
          notify_emails_to: "ada@example.com",
          notify_recipients: "0",
          authenticated_recipients: "1"
        }
      }
      assert_response :redirect
    end

    push = Push.order(:id).last
    assert_equal "ada@example.com", push.notify_emails_to
    assert_not push.notify_recipients
    assert push.authenticated_recipients
  end

  test "create doesn't enqueue SendNotifyByEmailJob when user is not signed in" do
    sign_out @user

    assert_no_enqueued_jobs(only: SendNotifyByEmailJob) do
      post pushes_path, params: {
        push: {
          kind: "text",
          payload: "secret",
          notify_emails_to: "someone@example.com",
          notify_emails_to_locale: "fr"
        }
      }

      assert_response :unprocessable_content
      assert_includes response.body, "Recipient emails are not allowed for pushes created by anonymous users"
    end
  end

  test "create doesn't enqueue SendNotifyByEmailJob when feature is disabled" do
    Settings.notify_by_email.enabled = false
    Rails.application.reload_routes!

    assert_no_enqueued_jobs(only: SendNotifyByEmailJob) do
      post pushes_path, params: {
        push: {
          kind: "text",
          payload: "secret",
          notify_emails_to: "someone@example.com",
          notify_emails_to_locale: "fr"
        }
      }

      assert_response :unprocessable_content
      assert_includes response.body, "Recipient emails cannot be used when notify by email feature is not available"
      assert_includes response.body, "Notification language cannot be used when notify by email feature is not available"
      assert_includes response.body, "Notify recipients cannot be used when notify by email feature is not available"
    end
  end

  test "create doesn't enqueue SendNotifyByEmailJob when email service is not configured" do
    Settings.mail.smtp_address = nil

    assert_no_enqueued_jobs(only: SendNotifyByEmailJob) do
      post pushes_path, params: {
        push: {
          kind: "text",
          payload: "secret",
          notify_emails_to: "someone@example.com",
          notify_emails_to_locale: "fr"
        }
      }

      assert_response :unprocessable_content
      assert_includes response.body, "Recipient emails cannot be used when notify by email feature is not available"
      assert_includes response.body, "Notification language cannot be used when notify by email feature is not available"
      assert_includes response.body, "Notify recipients cannot be used when notify by email feature is not available"
    end
  end

  test "create doesn't enqueue SendNotifyByEmailJob if any mail is not provided" do
    assert_no_enqueued_jobs(only: SendNotifyByEmailJob) do
      post pushes_path, params: {
        push: {
          kind: "text",
          payload: "secret",
          notify_emails_to: "",
          notify_emails_to_locale: "fr"
        }
      }
    end

    assert_response :redirect

    push_url_token = response.redirect_url.match(/\/p\/(.*)\/preview/)[1]
    push = Push.find_by(url_token: push_url_token)

    creation_logs = push.audit_logs.where(kind: :creation)
    assert_equal 1, creation_logs.count

    # creation_email_send log is inside the transaction and should rollback.
    creation_email_send_logs = push.audit_logs.where(kind: :creation_email_send)
    assert_equal 0, creation_email_send_logs.count
  end

  # edit
  test "edit does not show notify_emails_to field when push is edited" do
    get edit_push_path(@push)

    assert_select "input[name=?]", "push[notify_emails_to]", count: 0
  end

  # preview
  test "preview does not show notify_emails_to when feature is disabled" do
    Settings.notify_by_email.enabled = false
    Rails.application.reload_routes!

    get preview_push_path(@push)

    assert_select "input[name=?]", "push[notify_emails_to]", count: 0
    assert_select "div.collapse#notifyByEmailCollapse", count: 0
  end

  test "preview does not show the notify by email form" do
    get preview_push_path(@push)

    assert_select "input[name=?]", "push[notify_emails_to]", count: 0
    assert_select "div.collapse#notifyByEmailCollapse", count: 0
  end

  # notify_emails
  test "notify_emails returns not found when feature is disabled" do
    Settings.notify_by_email.enabled = false
    Rails.application.reload_routes!

    post "/p/#{@push.url_token}/notify_emails", params: {
      push: {
        notify_emails_to: "recipient@example.com",
        notify_emails_to_locale: "en"
      }
    }

    assert_response :not_found
  end

  test "notify_emails enqueues SendNotifyByEmailJob when user is signed in and params present" do
    assert_enqueued_with(job: SendNotifyByEmailJob) do
      post notify_emails_push_path(@push), params: {
        push: {
          notify_emails_to: "recipient@example.com",
          notify_emails_to_locale: "en"
        }
      }
    end
  end

  test "notify_emails redirects with an alert when validation fails" do
    post notify_emails_push_path(@push), params: {
      push: {
        notify_emails_to: "invalid-email, another-invalid",
        notify_emails_to_locale: "fr"
      }
    }

    assert_redirected_to preview_push_path(@push)
    assert_match(/invalid/i, flash[:alert])
  end

  test "notify_emails redirects to preview when user is not signed in and disable_logins is true" do
    Settings.disable_logins = true
    sign_out @user

    post notify_emails_push_path(@push), params: {
      push: {
        notify_emails_to: "recipient@example.com"
      }
    }

    assert_response :redirect
    assert_redirected_to new_user_session_path
  end

  test "notify_emails redirects non-owner to root" do
    sign_in users(:luca)

    post notify_emails_push_path(@push), params: {
      push: {
        notify_emails_to: "recipient@example.com"
      }
    }

    assert_redirected_to root_url
  end

  test "notify_emails fails with error when user login is disabled" do
    Settings.disable_logins = true

    post notify_emails_push_path(@push), params: {
      push: {
        notify_emails_to: "recipient@example.com"
      }
    }

    assert_redirected_to preview_push_path(@push)
    assert_match(/not available/i, flash[:alert])
  end

  test "notify_emails redirects to preview when push does not belong to user and disable_logins is false" do
    sign_out @user

    post notify_emails_push_path(@push), params: {
      push: {
        notify_emails_to: "recipient@example.com"
      }
    }

    assert_response :redirect
    assert_redirected_to new_user_session_path
    assert_nil flash[:notice]
  end

  test "access is rate limited after five attempts per push" do
    @push.update!(passphrase: "secret")

    5.times do |i|
      post access_push_path(@push), params: {passphrase: "wrong#{i}"}
      assert_response :redirect
    end

    post access_push_path(@push), params: {passphrase: "wrong5"}

    assert_response :redirect
    assert_redirected_to passphrase_push_path(@push)
    assert_match(/Too many passphrase attempts/, flash[:alert])
  end

  test "notify_emails is rate limited after five bursts per user" do
    Rails.cache.clear

    5.times do |i|
      post notify_emails_push_path(@push), params: {
        push: {
          notify_emails_to: "recipient#{i}@example.com"
        }
      }
    end

    post notify_emails_push_path(@push), params: {
      push: {
        notify_emails_to: "recipient5@example.com"
      }
    }

    assert_response :redirect
    assert_redirected_to preview_push_path(@push)
    assert_match(/Too many email notification requests/, flash[:alert])
  end
end
