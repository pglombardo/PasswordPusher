# frozen_string_literal: true

require "test_helper"

class ApiAuthenticatedRecipientsTest < ActionDispatch::IntegrationTest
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

  test "v2 default true does not fail a create that has no recipient emails" do
    Settings.authenticated_recipients.default = true

    post "/api/v2/pushes",
      params: {push: {payload: "api-secret"}},
      as: :json

    assert_response :created
    assert_equal false, JSON.parse(response.body)["authenticated_recipients"]
  end

  test "v2 default true turns the flag on when recipient emails are present" do
    Settings.authenticated_recipients.default = true

    post "/api/v2/pushes",
      params: {push: {payload: "api-secret", notify_emails_to: "ada@example.com"}},
      headers: bearer_headers,
      as: :json

    assert_response :created
    assert_equal true, JSON.parse(response.body)["authenticated_recipients"]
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
    assert_equal "is not available", JSON.parse(response.body)["authenticated_recipients"][0]
  end

  test "v1 create and retrieve stay unchanged when the flag is omitted" do
    post "/p.json",
      params: {password: {payload: "v1-secret"}},
      as: :json

    assert_response :created
    body = JSON.parse(response.body)
    assert_equal false, body["authenticated_recipients"]

    get "/p/#{body["url_token"]}.json", as: :json

    assert_response :success
    assert_equal "v1-secret", JSON.parse(response.body)["payload"]
  end

  test "v1 create ignores authenticated_recipients" do
    post "/p.json",
      params: {password: {payload: "v1-secret", authenticated_recipients: true}},
      headers: bearer_headers,
      as: :json

    assert_response :created
    body = JSON.parse(response.body)
    assert_equal false, body["authenticated_recipients"]
    assert_equal "v1-secret", Push.find_by!(url_token: body["url_token"]).payload
  end

  test "v1 retrieve of an opted-in push requires browser verification" do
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

    url_token = JSON.parse(response.body)["url_token"]

    get "/p/#{url_token}.json", as: :json

    assert_response :forbidden
    assert_equal "email_verification_required", JSON.parse(response.body)["error"]
    assert_equal 0, Push.find_by!(url_token: url_token).view_count
  end

  test "v1 ignores notify_emails_to and does not send mail" do
    assert_no_enqueued_jobs only: SendNotifyByEmailJob do
      post "/p.json",
        params: {password: {payload: "v1-secret", notify_emails_to: "ada@example.com"}},
        headers: bearer_headers,
        as: :json
    end

    assert_response :created
    push = Push.find_by!(url_token: JSON.parse(response.body)["url_token"])
    assert_nil push.notify_emails_to
    assert_not push.authenticated_recipients
  end

  private

  def bearer_headers
    {"Authorization" => "Bearer #{api_token_for(@user)}"}
  end
end
