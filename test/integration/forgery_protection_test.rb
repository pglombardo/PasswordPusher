# frozen_string_literal: true

require "test_helper"

class ForgeryProtectionTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  setup do
    @previous_allow_forgery_protection = ActionController::Base.allow_forgery_protection
    ActionController::Base.allow_forgery_protection = true

    @mr_admin = users(:mr_admin)
    @luca = users(:luca)
    @one = users(:one)
  end

  teardown do
    ActionController::Base.allow_forgery_protection = @previous_allow_forgery_protection
    Settings.reload!
  end

  def test_forgery_protection_admin_promote_without_token_is_rejected
    sign_in @mr_admin

    assert_no_changes -> { @luca.reload.admin? } do
      patch promote_admin_user_path(@luca)
    end

    assert_response :unprocessable_content
  end

  def test_forgery_protection_admin_promote_json_suffix_without_token_is_rejected
    sign_in @mr_admin

    assert_no_changes -> { @luca.reload.admin? } do
      patch "#{promote_admin_user_path(@luca)}.json"
    end

    assert_response :unprocessable_content
  end

  def test_forgery_protection_admin_promote_format_param_without_token_is_rejected
    sign_in @mr_admin

    assert_no_changes -> { @luca.reload.admin? } do
      patch promote_admin_user_path(@luca), params: {format: "json"}
    end

    assert_response :unprocessable_content
  end

  def test_forgery_protection_admin_revoke_without_token_is_rejected
    sign_in @mr_admin
    ActiveRecord::Base.connection.execute(
      ActiveRecord::Base.sanitize_sql_array(["UPDATE users SET admin=true WHERE users.id=?", @luca.id])
    )
    @luca.reload

    assert_no_changes -> { @luca.reload.admin? } do
      patch revoke_admin_user_path(@luca)
    end

    assert_response :unprocessable_content
  end

  def test_forgery_protection_admin_destroy_without_token_is_rejected
    sign_in @mr_admin

    assert_no_difference("User.count") do
      delete admin_user_path(@luca)
    end

    assert_response :unprocessable_content
    assert User.exists?(@luca.id)
  end

  def test_forgery_protection_admin_destroy_json_suffix_without_token_is_rejected
    sign_in @mr_admin

    assert_no_difference("User.count") do
      delete "#{admin_user_path(@luca)}.json"
    end

    assert_response :unprocessable_content
    assert User.exists?(@luca.id)
  end

  def test_forgery_protection_admin_destroy_format_param_without_token_is_rejected
    sign_in @mr_admin

    assert_no_difference("User.count") do
      delete admin_user_path(@luca), params: {format: "json"}
    end

    assert_response :unprocessable_content
    assert User.exists?(@luca.id)
  end

  def test_forgery_protection_admin_promote_with_token_succeeds
    sign_in @mr_admin
    token = authenticity_token_from(admin_users_path)

    patch promote_admin_user_path(@luca), headers: {"X-CSRF-Token" => token}

    assert_response :redirect
    assert @luca.reload.admin?
  end

  def test_forgery_protection_admin_promote_json_suffix_with_token_succeeds
    sign_in @mr_admin
    token = authenticity_token_from(admin_users_path)

    patch "#{promote_admin_user_path(@luca)}.json", headers: {"X-CSRF-Token" => token}

    assert @luca.reload.admin?
  end

  def test_forgery_protection_admin_promote_format_param_with_token_succeeds
    sign_in @mr_admin
    token = authenticity_token_from(admin_users_path)

    patch promote_admin_user_path(@luca),
      params: {format: "json"},
      headers: {"X-CSRF-Token" => token}

    assert @luca.reload.admin?
  end

  def test_forgery_protection_admin_destroy_with_token_succeeds
    sign_in @mr_admin
    token = authenticity_token_from(admin_users_path)

    assert_difference("User.count", -1) do
      delete admin_user_path(@luca), headers: {"X-CSRF-Token" => token}
    end

    assert_response :redirect
    assert_not User.exists?(@luca.id)
  end

  def test_forgery_protection_user_registration_destroy_without_token_is_rejected
    sign_in @luca

    assert_no_difference("User.count") do
      delete user_registration_path
    end

    assert_response :unprocessable_content
    assert User.exists?(@luca.id)
  end

  def test_forgery_protection_user_registration_destroy_with_token_succeeds
    sign_in @luca
    token = authenticity_token_from(edit_user_registration_path)

    assert_difference("User.count", -1) do
      delete user_registration_path, headers: {"X-CSRF-Token" => token}
    end

    assert_redirected_to root_path
  end

  def test_forgery_protection_session_api_v2_create_without_token_is_rejected
    sign_in @luca

    assert_no_difference("Push.count") do
      post "/api/v2/pushes",
        params: {push: {payload: "session-create"}},
        as: :json
    end

    assert_response :unprocessable_content
  end

  def test_forgery_protection_session_api_v2_create_with_token_succeeds
    sign_in @luca
    token = authenticity_token_from(root_path)

    assert_difference("Push.count", 1) do
      post "/api/v2/pushes",
        params: {push: {payload: "session-create"}},
        headers: {"X-CSRF-Token" => token},
        as: :json
    end

    assert_response :created
  end

  def test_forgery_protection_api_token_create_succeeds_without_browser_token
    assert_difference("Push.count", 1) do
      post "/api/v2/pushes",
        params: {push: {payload: "bearer-create"}},
        headers: {"Authorization" => "Bearer #{api_token_for(@luca)}"},
        as: :json
    end

    assert_response :created
  end

  def test_forgery_protection_legacy_api_token_create_succeeds_without_browser_token
    assert_difference("Push.count", 1) do
      post "/api/v2/pushes",
        params: {push: {payload: "legacy-create"}},
        headers: {
          "X-User-Email" => @luca.email,
          "X-User-Token" => api_token_for(@luca)
        },
        as: :json
    end

    assert_response :created
  end

  def test_forgery_protection_anonymous_api_v2_create_succeeds
    assert_difference("Push.count", 1) do
      post "/api/v2/pushes",
        params: {push: {payload: "anonymous-create"}},
        as: :json
    end

    assert_response :created
  end

  def test_forgery_protection_anonymous_api_v2_generate_succeeds
    post "/api/v2/generate",
      params: {type: "pin", length: 6},
      as: :json

    assert_response :success
    assert JSON.parse(response.body)["results"].present?
  end

  def test_forgery_protection_session_api_v2_generate_without_token_is_rejected
    sign_in @luca

    post "/api/v2/generate",
      params: {type: "pin", length: 6},
      as: :json

    assert_response :unprocessable_content
  end

  def test_forgery_protection_session_api_v2_generate_with_token_succeeds
    sign_in @luca
    token = authenticity_token_from(root_path)

    post "/api/v2/generate",
      params: {type: "pin", length: 6},
      headers: {"X-CSRF-Token" => token},
      as: :json

    assert_response :success
  end

  def test_forgery_protection_api_token_generate_succeeds_without_browser_token
    post "/api/v2/generate",
      params: {type: "pin", length: 6},
      headers: {"Authorization" => "Bearer #{api_token_for(@one)}"},
      as: :json

    assert_response :success
  end

  def test_forgery_protection_mission_control_jobs_inherits_application_controller
    assert_equal "ApplicationController", Rails.application.config.mission_control.jobs.base_controller_class
    assert MissionControl::Jobs::ApplicationController < ApplicationController

    callbacks = MissionControl::Jobs::ApplicationController._process_action_callbacks.map(&:filter)
    assert_includes callbacks, :verify_authenticity_token
  end

  def test_forgery_protection_mission_control_jobs_post_without_token_is_rejected
    sign_in @mr_admin

    post "/admin/jobs/applications/placeholder/queues/default/pause"

    assert_response :unprocessable_content
  end

  private

  def authenticity_token_from(path)
    get path
    assert_response :success
    token = css_select('meta[name="csrf-token"]').first&.[]("content")
    assert token.present?
    token
  end
end
