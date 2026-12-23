# frozen_string_literal: true

require "test_helper"

class ApiV2AuthenticatedRecipientsTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    Settings.mail.smtp_address = "smtp.example.com"
    @user = users(:one)
  end

  teardown do
    Settings.reload!
  end

  test "v2 create with emails and the flag returns the boolean" do
    post "/api/v2/pushes",
      params: {
        push: {
          payload: "api-secret",
          notify_emails_to: "ada@example.com",
          authenticated_recipients: true
        }
      },
      headers: bearer_headers,
      as: :json

    assert_response :created
    body = JSON.parse(response.body)
    assert_equal true, body["authenticated_recipients"]
    assert_equal true, body["notify_recipients"]

    get "/api/v2/pushes/#{body["url_token"]}", as: :json

    assert_response :forbidden
    denied = JSON.parse(response.body)
    assert_equal "email_verification_required", denied["error"]
    assert_equal 0, Push.find_by!(url_token: body["url_token"]).view_count
  end

  test "v2 can keep recipient emails without emailing the link" do
    assert_no_enqueued_jobs only: SendNotifyByEmailJob do
      post "/api/v2/pushes",
        params: {
          push: {
            payload: "api-secret",
            notify_emails_to: "ada@example.com",
            notify_recipients: false,
            authenticated_recipients: true
          }
        },
        headers: bearer_headers,
        as: :json
    end

    assert_response :created
    body = JSON.parse(response.body)
    assert_equal false, body["notify_recipients"]
    assert_equal true, body["authenticated_recipients"]
    assert_equal "ada@example.com", body["notify_emails_to"]
  end

  test "v2 omits the flag and keeps today's behavior" do
    post "/api/v2/pushes",
      params: {push: {payload: "api-secret"}},
      as: :json

    assert_response :created
    body = JSON.parse(response.body)
    assert_equal false, body["authenticated_recipients"]

    get "/api/v2/pushes/#{body["url_token"]}", as: :json

    assert_response :success
    assert_equal "api-secret", JSON.parse(response.body)["payload"]
  end

  test "v2 rejects an explicit flag without recipient emails" do
    post "/api/v2/pushes",
      params: {push: {payload: "api-secret", authenticated_recipients: true}},
      headers: bearer_headers,
      as: :json

    assert_response :unprocessable_content
    body = JSON.parse(response.body)
    assert_equal "requires recipient emails", body["authenticated_recipients"][0]
  end

  test "v2 omits the flag and leaves verification off when recipient emails are present" do
    post "/api/v2/pushes",
      params: {push: {payload: "api-secret", notify_emails_to: "ada@example.com"}},
      headers: bearer_headers,
      as: :json

    assert_response :created
    body = JSON.parse(response.body)
    assert_equal false, body["authenticated_recipients"]
    assert_equal true, body["notify_recipients"]
    assert_equal "ada@example.com", body["notify_emails_to"]
  end

  test "v2 rejects an explicit flag when the feature is disabled" do
    Settings.authenticated_recipients.enabled = false

    post "/api/v2/pushes",
      params: {
        push: {
          payload: "api-secret",
          notify_emails_to: "ada@example.com",
          authenticated_recipients: true
        }
      },
      headers: bearer_headers,
      as: :json

    assert_response :unprocessable_content
    assert_equal "cannot be used when authenticated recipients feature is not available", JSON.parse(response.body)["authenticated_recipients"][0]
  end

  private

  def bearer_headers
    {"Authorization" => "Bearer #{api_token_for(@user)}"}
  end
end
