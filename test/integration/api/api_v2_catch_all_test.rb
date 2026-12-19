# frozen_string_literal: true

require "test_helper"

class ApiV2CatchAllTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:luca)
  end

  JSON_ACCEPT = {"Accept" => "application/json"}.freeze
  HTML_ACCEPT = {"Accept" => "text/html"}.freeze

  def test_get_requests_returns_json_404_with_json_accept
    get "/api/v2/requests", headers: JSON_ACCEPT
    assert_api_v2_not_found
  end

  def test_get_requests_returns_json_404_without_accept
    get "/api/v2/requests"
    assert_api_v2_not_found
  end

  def test_get_requests_returns_json_404_with_html_accept
    get "/api/v2/requests", headers: HTML_ACCEPT
    assert_api_v2_not_found
  end

  def test_get_workspaces_returns_json_404_with_json_accept
    get "/api/v2/workspaces", headers: JSON_ACCEPT
    assert_api_v2_not_found
  end

  def test_get_workspaces_returns_json_404_without_accept
    get "/api/v2/workspaces"
    assert_api_v2_not_found
  end

  def test_get_workspaces_returns_json_404_with_html_accept
    get "/api/v2/workspaces", headers: HTML_ACCEPT
    assert_api_v2_not_found
  end

  def test_get_nested_unknown_path_returns_json_404_with_json_accept
    get "/api/v2/requests/abc/audit", headers: JSON_ACCEPT
    assert_api_v2_not_found
  end

  def test_get_nested_unknown_path_returns_json_404_without_accept
    get "/api/v2/requests/abc/audit"
    assert_api_v2_not_found
  end

  def test_get_nested_unknown_path_returns_json_404_with_html_accept
    get "/api/v2/requests/abc/audit", headers: HTML_ACCEPT
    assert_api_v2_not_found
  end

  def test_post_requests_returns_json_404_with_json_accept
    post "/api/v2/requests", headers: JSON_ACCEPT
    assert_api_v2_not_found
  end

  def test_post_requests_returns_json_404_without_accept
    post "/api/v2/requests"
    assert_api_v2_not_found
  end

  def test_post_requests_returns_json_404_with_html_accept
    post "/api/v2/requests", headers: HTML_ACCEPT
    assert_api_v2_not_found
  end

  def test_post_requests_returns_json_404_with_api_token
    post "/api/v2/requests",
      headers: JSON_ACCEPT.merge("Authorization" => "Bearer #{api_token_for(@user)}")
    assert_api_v2_not_found
  end

  def test_post_requests_returns_json_404_without_csrf_when_forgery_protection_enabled
    with_forgery_protection do
      post "/api/v2/requests", headers: JSON_ACCEPT
      assert_api_v2_not_found
    end
  end

  def test_post_requests_returns_json_404_for_signed_in_session_without_csrf
    with_forgery_protection do
      sign_in @user
      post "/api/v2/requests", headers: JSON_ACCEPT
      assert_api_v2_not_found
    end
  end

  def test_post_requests_returns_json_404_for_signed_in_session_with_html_accept_without_csrf
    with_forgery_protection do
      sign_in @user
      post "/api/v2/requests", headers: HTML_ACCEPT
      assert_api_v2_not_found
    end
  end

  def test_patch_and_delete_unknown_paths_return_json_404
    patch "/api/v2/workspaces", headers: JSON_ACCEPT
    assert_api_v2_not_found

    delete "/api/v2/requests/abc", headers: HTML_ACCEPT
    assert_api_v2_not_found
  end

  def test_existing_version_endpoint_still_succeeds
    get "/api/v2/version"
    assert_response :success
    json = JSON.parse(response.body)
    assert json.key?("application_version")
    assert_equal "2.1", json["api_version"]
  end

  def test_existing_version_endpoint_still_succeeds_with_json_accept
    get "/api/v2/version", headers: JSON_ACCEPT
    assert_response :success
    json = JSON.parse(response.body)
    assert_equal "2.1", json["api_version"]
  end

  def test_existing_version_endpoint_still_succeeds_with_html_accept
    get "/api/v2/version", headers: HTML_ACCEPT
    assert_response :success
    json = JSON.parse(response.body)
    assert_equal "2.1", json["api_version"]
  end

  def test_existing_pushes_create_still_succeeds
    assert_difference("Push.count", 1) do
      post "/api/v2/pushes",
        params: {push: {payload: "catch-all-regression"}},
        as: :json
    end

    assert_response :created
    body = JSON.parse(response.body)
    assert body["url_token"].present?
  end

  def test_existing_pushes_show_still_succeeds
    push = pushes(:test_push)

    get "/api/v2/pushes/#{push.url_token}", headers: JSON_ACCEPT

    assert_response :success
    body = JSON.parse(response.body)
    assert_equal push.url_token, body["url_token"]
  end

  private

  def assert_api_v2_not_found
    assert_response :not_found
    assert_equal "application/json; charset=utf-8", response.content_type
    assert_equal({"error" => "not-found"}, JSON.parse(response.body))
  end

  def with_forgery_protection
    previous = ActionController::Base.allow_forgery_protection
    ActionController::Base.allow_forgery_protection = true
    yield
  ensure
    ActionController::Base.allow_forgery_protection = previous
  end
end
