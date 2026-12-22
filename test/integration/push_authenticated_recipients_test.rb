# frozen_string_literal: true

require "test_helper"

class PushAuthenticatedRecipientsTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    Settings.mail.smtp_address = "smtp.example.com"
    @user = users(:one)
  end

  teardown do
    Settings.reload!
  end

  test "opening the link does not burn a view before the code is entered" do
    push = create_protected_push

    get push_path(push)

    assert_redirected_to email_challenge_push_path(push)
    assert_equal 0, push.reload.view_count
  end

  test "an allowlisted email is mailed and any other address gets the same response" do
    push = create_protected_push
    sent = "If that email address is authorized, a verification code has been sent."

    assert_enqueued_jobs 1, only: SendEmailChallengeJob do
      post email_challenge_push_path(push), params: {email: "Ada@Example.com"}
    end
    assert_redirected_to email_otp_push_path(push, email: "ada@example.com")
    assert_equal sent, flash[:notice]
    assert_audit_log_created(push, :email_challenge_requested)

    assert_no_enqueued_jobs only: SendEmailChallengeJob do
      post email_challenge_push_path(push), params: {email: "other@example.com"}
    end
    assert_redirected_to email_otp_push_path(push, email: "other@example.com")
    assert_equal sent, flash[:notice]
    assert_equal 0, push.reload.view_count
  end

  test "a correct code reveals the secret and a wrong code does not" do
    push = create_protected_push
    code = issue_code(push)

    post email_otp_push_path(push), params: {email: "ada@example.com", otp: "000000"}

    assert_redirected_to email_otp_push_path(push, email: "ada@example.com")
    assert_equal 0, push.reload.view_count
    assert_audit_log_created(push, :email_challenge_failed)

    post email_otp_push_path(push), params: {email: "ada@example.com", otp: code}
    follow_redirect!

    assert_response :success
    assert_includes response.body, "top-secret"
    assert_equal 1, push.reload.view_count
    assert_audit_log_created(push, :email_challenge_verified)
  end

  test "passphrase is still required after the code" do
    push = create_protected_push(passphrase: "gate")
    code = issue_code(push)

    post email_otp_push_path(push), params: {email: "ada@example.com", otp: code}
    assert_redirected_to push_path(push)

    get push_path(push)
    assert_redirected_to passphrase_push_path(push)
    assert_equal 0, push.reload.view_count

    post access_push_path(push), params: {passphrase: "gate"}
    follow_redirect!

    assert_response :success
    assert_includes response.body, "top-secret"
  end

  test "an already expired push skips the email gate" do
    push = create_protected_push
    push.update!(expired: true)

    get push_path(push)

    assert_response :success
    assert_select "body"
  end

  test "anonymous cannot create a push with authenticated recipients" do
    assert_no_difference("Push.count") do
      post pushes_path, params: {
        push: {kind: "text", payload: "anon-secret", authenticated_recipients: "1"}
      }
    end

    assert_response :unprocessable_entity
    assert_includes response.body, "Authenticated recipients is not allowed for pushes created by anonymous users"
  end

  test "don't allow creating a push with authenticated recipients when the feature is disabled" do
    Settings.authenticated_recipients.enabled = false

    sign_in @user
    assert_no_enqueued_jobs only: SendEmailChallengeJob do
      post pushes_path, params: {
        push: {
          kind: "text",
          payload: "top-secret",
          notify_emails_to: "ada@example.com",
          authenticated_recipients: "1"
        }
      }
    end
    assert_response :unprocessable_entity
    assert_includes response.body, "Authenticated recipients cannot be used when authenticated recipients feature is not available"
  end

  test "audit page renders the email challenge events" do
    push = create_protected_push
    push.audit_logs.create!(kind: :email_challenge_requested, ip: "127.0.0.1")
    push.audit_logs.create!(kind: :email_challenge_verified, ip: "127.0.0.1")
    push.audit_logs.create!(kind: :email_challenge_failed, ip: "127.0.0.1")

    sign_in @user
    get audit_push_path(push)

    assert_response :success
    assert_includes response.body, "Verification code sent"
    assert_includes response.body, "Recipient verified"
    assert_includes response.body, "Failed email verification"
  end

  test "is not allowed to retrieve a push with authenticated recipients for API requests" do
    push = create_protected_push
    get api_v2_push_path(push)
    assert_response :forbidden
    assert_includes response.body, "This push requires email verification. Open the secret URL in a browser to complete verification."

    get password_path(push, format: :json)
    assert_response :forbidden
    assert_includes response.body, "This push requires email verification. Open the secret URL in a browser to complete verification."
  end

  private

  def create_protected_push(passphrase: nil)
    sign_in @user
    post pushes_path, params: {
      push: {
        kind: "text",
        payload: "top-secret",
        notify_emails_to: "ada@example.com",
        authenticated_recipients: "1",
        passphrase: passphrase
      }
    }
    sign_out @user
    Push.order(:id).last
  end

  def issue_code(push)
    code = nil
    EmailChallenge.stub(:generate_code, "123456") do
      post email_challenge_push_path(push), params: {email: "ada@example.com"}
      code = "123456"
    end
    code
  end
end
