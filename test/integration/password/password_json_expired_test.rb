# frozen_string_literal: true

require "test_helper"

class PasswordJsonExpiredTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  setup do
    @luca = users(:luca)
  end

  def test_basic_json_expired
    post passwords_path(format: :json),
      params: {password: {payload: "testpw", name: "Test Password", note: "This is a test password"}},
      headers: {"X-User-Email": @luca.email, "X-User-Token": api_token_for(@luca)}
    assert_response :success

    res = JSON.parse(@response.body)
    # Delete the new password via json e.g. /p/<url_token>.json
    delete "/p/#{res["url_token"]}.json"
    assert_response :success

    get expired_passwords_path(format: :json), headers: {"X-User-Email": @luca.email, "X-User-Token": api_token_for(@luca)}
    assert_response :success

    res = JSON.parse(@response.body)
    first_res = res.first
    assert_not first_res.key?("payload")
    assert first_res.key?("url_token")
    assert first_res.key?("name")
    assert_equal "Test Password", first_res["name"]
    assert first_res.key?("note")
    assert_equal "This is a test password", first_res["note"]
    assert first_res.key?("expired")
    assert_equal true, first_res["expired"]
    assert first_res.key?("expired_on")
    assert first_res.key?("deleted")
    assert_equal true, first_res["deleted"]
    assert first_res.key?("deletable_by_viewer")
    assert_equal first_res.keys.sort, ["authenticated_recipients", "notify_recipients", "created_at", "days_remaining", "deletable_by_viewer", "deleted", "expire_after_days", "expire_after_views", "expired", "expired_on", "html_url", "json_url", "name", "note", "passphrase", "retrieval_step", "updated_at", "url_token", "views_remaining"].sort
    assert_equal first_res.except("url_token", "created_at", "updated_at", "html_url", "json_url", "expired_on"), {
      "expire_after_views" => 5,
      "expired" => true,
      "deletable_by_viewer" => true,
      "retrieval_step" => true,
      "authenticated_recipients" => false,
      "notify_recipients" => false,
      "passphrase" => nil,
      "expire_after_days" => 7,
      "days_remaining" => 7,
      "views_remaining" => 5,
      "deleted" => true,
      "note" => "This is a test password",
      "name" => "Test Password"
    }
  end
end
