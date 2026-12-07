# frozen_string_literal: true

require "test_helper"

class ScimUsersTest < ActionDispatch::IntegrationTest
  def scim_headers(token)
    {"Authorization" => "Bearer #{token}", "Content-Type" => Scim::BaseController::SCIM_CONTENT_TYPE}
  end

  def make_scim_ready!
    AuthenticationSetting.current.update!(scim_enabled: true)
    AuthenticationSetting.current.regenerate_scim_bearer_token!
  end

  test "every endpoint 403s when SCIM is disabled, even with no token at all" do
    get scim_users_path
    assert_response :forbidden
    assert_equal "urn:ietf:params:scim:api:messages:2.0:Error", JSON.parse(response.body)["schemas"].first
  end

  test "401s with a missing or wrong bearer token once SCIM is enabled" do
    make_scim_ready!

    get scim_users_path
    assert_response :unauthorized

    get scim_users_path, headers: {"Authorization" => "Bearer not-the-real-token"}
    assert_response :unauthorized
  end

  test "creates a user, finds it by filter, then deactivates and reactivates it via PATCH" do
    token = make_scim_ready!
    headers = scim_headers(token)

    post scim_users_path, params: {userName: "scimuser@example.org"}.to_json, headers: headers
    assert_response :created
    body = JSON.parse(response.body)
    assert_equal "scimuser@example.org", body["userName"]
    assert body["active"]
    user_id = body["id"]

    user = User.find(user_id)
    assert user.confirmed_at.present?
    assert_not user.deactivated?

    get scim_users_path, params: {filter: 'userName eq "scimuser@example.org"'}, headers: headers
    assert_response :success
    assert_equal 1, JSON.parse(response.body)["totalResults"]
    assert_equal user_id, JSON.parse(response.body)["Resources"].first["id"]

    patch scim_user_path(user_id),
      params: {Operations: [{op: "replace", path: "active", value: false}]}.to_json,
      headers: headers
    assert_response :success
    assert_not JSON.parse(response.body)["active"]
    assert user.reload.deactivated?
    assert_equal 1, AuthenticationEvent.where(event: "scim_deprovision", provider: "scim").count

    patch scim_user_path(user_id),
      params: {Operations: [{op: "replace", path: "active", value: true}]}.to_json,
      headers: headers
    assert_response :success
    assert JSON.parse(response.body)["active"]
    assert_not user.reload.deactivated?
  end

  test "a duplicate userName on create is a 409, not a silent link to the existing account" do
    token = make_scim_ready!
    user = User.create!(email: "dup@example.org", password: SecureRandom.hex(32), confirmed_at: Time.current)

    post scim_users_path, params: {userName: "dup@example.org"}.to_json, headers: scim_headers(token)
    assert_response :conflict
    assert_equal 1, User.where(email: "dup@example.org").count
    assert_equal user, User.find_by(email: "dup@example.org")
  end

  test "DELETE deactivates the account rather than destroying it" do
    token = make_scim_ready!
    user = User.create!(email: "todelete@example.org", password: SecureRandom.hex(32), confirmed_at: Time.current)
    push = Push.create!(user: user, kind: "text", payload: "secret", url_token: "todeletetoken")

    delete scim_user_path(user.id), headers: scim_headers(token)
    assert_response :no_content

    assert user.reload.deactivated?
    assert Push.exists?(push.id)
  end

  test "a deactivated user cannot sign in, and an already-live session is ended on the next request" do
    token = make_scim_ready!
    user = User.create!(email: "live@example.org", password: "password12345", confirmed_at: Time.current)

    sign_in user

    patch scim_user_path(user.id),
      params: {Operations: [{op: "replace", path: "active", value: false}]}.to_json,
      headers: scim_headers(token)
    assert_response :success

    get root_path
    assert_redirected_to new_user_session_path

    post user_session_path, params: {user: {email: "live@example.org", password: "password12345"}}
    assert_equal "Your account has been deactivated.", flash[:alert]
  end
end
