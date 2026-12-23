# frozen_string_literal: true

require "test_helper"
require "rotp"

class ForgeryProtectionTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  setup do
    @previous_allow_forgery_protection = ActionController::Base.allow_forgery_protection
    ActionController::Base.allow_forgery_protection = true

    @mr_admin = users(:mr_admin)
    @luca = users(:luca)
    @one = users(:one)
    @two = users(:two)
  end

  teardown do
    ActionController::Base.allow_forgery_protection = @previous_allow_forgery_protection
    Settings.reload!
  end

  def test_admin_role_change_requires_authenticity_token
    sign_in @mr_admin

    assert_no_changes -> { @luca.reload.admin? } do
      patch promote_admin_user_path(@luca)
    end

    assert_redirected_to root_path
    assert_equal session_expired_message, flash[:alert]
  end

  def test_admin_role_change_requires_authenticity_token_for_alternate_formats
    sign_in @mr_admin

    assert_no_changes -> { @luca.reload.admin? } do
      patch "#{promote_admin_user_path(@luca)}.json"
    end
    assert_response :unprocessable_content

    assert_no_changes -> { @luca.reload.admin? } do
      patch promote_admin_user_path(@luca), params: {format: "json"}
    end
    assert_response :unprocessable_content
  end

  def test_admin_role_revoke_requires_authenticity_token
    sign_in @mr_admin
    ActiveRecord::Base.connection.execute(
      ActiveRecord::Base.sanitize_sql_array(["UPDATE users SET admin=true WHERE users.id=?", @luca.id])
    )
    @luca.reload

    assert_no_changes -> { @luca.reload.admin? } do
      patch revoke_admin_user_path(@luca)
    end

    assert_redirected_to root_path
    assert_equal session_expired_message, flash[:alert]
  end

  def test_admin_user_deletion_requires_authenticity_token
    sign_in @mr_admin

    assert_no_difference("User.count") do
      delete admin_user_path(@luca)
    end

    assert_redirected_to root_path
    assert User.exists?(@luca.id)
  end

  def test_admin_user_deletion_requires_authenticity_token_for_alternate_formats
    sign_in @mr_admin

    assert_no_difference("User.count") do
      delete "#{admin_user_path(@luca)}.json"
    end
    assert_response :unprocessable_content
    assert User.exists?(@luca.id)

    assert_no_difference("User.count") do
      delete admin_user_path(@luca), params: {format: "json"}
    end
    assert_response :unprocessable_content
    assert User.exists?(@luca.id)
  end

  def test_admin_role_change_succeeds_with_authenticity_token
    sign_in @mr_admin
    token = authenticity_token_from(admin_users_path)

    patch promote_admin_user_path(@luca), headers: {"X-CSRF-Token" => token}

    assert_response :redirect
    assert @luca.reload.admin?
  end

  def test_admin_role_change_succeeds_with_authenticity_token_for_alternate_formats
    sign_in @mr_admin
    token = authenticity_token_from(admin_users_path)

    patch "#{promote_admin_user_path(@luca)}.json", headers: {"X-CSRF-Token" => token}
    assert @luca.reload.admin?

    ActiveRecord::Base.connection.execute(
      ActiveRecord::Base.sanitize_sql_array(["UPDATE users SET admin=false WHERE users.id=?", @luca.id])
    )
    @luca.reload

    token = authenticity_token_from(admin_users_path)
    patch promote_admin_user_path(@luca),
      params: {format: "json"},
      headers: {"X-CSRF-Token" => token}

    assert @luca.reload.admin?
  end

  def test_admin_user_deletion_succeeds_with_authenticity_token
    sign_in @mr_admin
    token = authenticity_token_from(admin_users_path)

    assert_difference("User.count", -1) do
      delete admin_user_path(@luca), headers: {"X-CSRF-Token" => token}
    end

    assert_response :redirect
    assert_not User.exists?(@luca.id)
  end

  def test_account_deletion_requires_authenticity_token
    sign_in @luca

    assert_no_difference("User.count") do
      delete user_registration_path
    end

    assert_redirected_to root_path
    assert User.exists?(@luca.id)
  end

  def test_account_deletion_succeeds_with_authenticity_token
    sign_in @luca
    token = authenticity_token_from(edit_user_registration_path)

    assert_difference("User.count", -1) do
      delete user_registration_path, headers: {"X-CSRF-Token" => token}
    end

    assert_redirected_to root_path
  end

  def test_session_api_write_requires_authenticity_token
    sign_in @luca

    assert_no_difference("Push.count") do
      post "/api/v2/pushes",
        params: {push: {payload: "session-create"}},
        as: :json
    end

    assert_response :unprocessable_content
  end

  def test_session_api_write_succeeds_with_authenticity_token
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

  def test_api_token_write_succeeds_without_browser_token
    assert_difference("Push.count", 1) do
      post "/api/v2/pushes",
        params: {push: {payload: "bearer-create"}},
        headers: {"Authorization" => "Bearer #{api_token_for(@luca)}"},
        as: :json
    end

    assert_response :created
  end

  def test_legacy_api_token_write_succeeds_without_browser_token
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

  def test_anonymous_api_write_succeeds_without_browser_token
    assert_difference("Push.count", 1) do
      post "/api/v2/pushes",
        params: {push: {payload: "anonymous-create"}},
        as: :json
    end

    assert_response :created
  end

  def test_anonymous_api_generate_succeeds_without_browser_token
    post "/api/v2/generate",
      params: {type: "pin", length: 6},
      as: :json

    assert_response :success
    assert JSON.parse(response.body)["results"].present?
  end

  def test_session_api_generate_requires_authenticity_token
    sign_in @luca

    post "/api/v2/generate",
      params: {type: "pin", length: 6},
      as: :json

    assert_response :unprocessable_content
  end

  def test_session_api_generate_succeeds_with_authenticity_token
    sign_in @luca
    token = authenticity_token_from(root_path)

    post "/api/v2/generate",
      params: {type: "pin", length: 6},
      headers: {"X-CSRF-Token" => token},
      as: :json

    assert_response :success
  end

  def test_api_token_generate_succeeds_without_browser_token
    post "/api/v2/generate",
      params: {type: "pin", length: 6},
      headers: {"Authorization" => "Bearer #{api_token_for(@one)}"},
      as: :json

    assert_response :success
  end

  def test_session_with_matching_api_token_skips_browser_token
    sign_in @luca

    assert_difference("Push.count", 1) do
      post "/api/v2/pushes",
        params: {push: {payload: "matching-token"}},
        headers: {"Authorization" => "Bearer #{api_token_for(@luca)}"},
        as: :json
    end

    assert_response :created
  end

  def test_session_with_different_api_token_requires_authenticity_token
    sign_in @luca

    assert_no_difference("Push.count") do
      post "/api/v2/pushes",
        params: {push: {payload: "foreign-token"}},
        headers: {"Authorization" => "Bearer #{api_token_for(@one)}"},
        as: :json
    end

    assert_response :unprocessable_content
  end

  def test_two_factor_sign_in_requires_authenticity_token
    enable_two_factor!(@two)

    post user_session_path, params: {
      user: {email: @two.email, password: "password12345"}
    }

    assert_redirected_to root_path
    assert_nil session[:otp_user_id]
    assert_nil session["warden.user.user.key"]

    post user_session_path, params: {otp_attempt: totp_code_for(@two)}

    assert_redirected_to root_path
    assert_nil session[:otp_user_id]
    assert_nil session["warden.user.user.key"]
  end

  def test_expired_session_redirects_anonymous_push_create
    token = authenticity_token_from_other_session

    assert_no_difference("Push.count") do
      post pushes_path,
        params: {push: {kind: "text", payload: "expired-session"}},
        headers: {"X-CSRF-Token" => token}
    end

    assert_redirected_to root_path
    assert_equal session_expired_message, flash[:alert]
  end

  def test_expired_session_redirects_push_access
    push = pushes(:test_push)
    push.update!(passphrase: "super-secret")
    token = authenticity_token_from_other_session

    post access_push_path(push),
      params: {passphrase: "super-secret"},
      headers: {"X-CSRF-Token" => token}

    assert_redirected_to root_path
    assert_equal session_expired_message, flash[:alert]
    assert_nil cookies["#{push.url_token}-p"]
  end

  def test_expired_session_signs_out_and_redirects
    token = authenticity_token_from_other_session
    sign_in @luca

    delete destroy_user_session_path, headers: {"X-CSRF-Token" => token}

    assert_redirected_to root_path
    assert_equal session_expired_message, flash[:alert]
    assert_nil session["warden.user.user.key"]
  end

  def test_expired_session_rejects_json_generate
    token = authenticity_token_from_other_session
    sign_in @luca

    post "/api/v2/generate",
      params: {type: "pin", length: 6},
      headers: {"X-CSRF-Token" => token},
      as: :json

    assert_response :unprocessable_content
  end

  def test_mission_control_jobs_inherits_application_controller
    assert_equal "ApplicationController", Rails.application.config.mission_control.jobs.base_controller_class
    assert MissionControl::Jobs::ApplicationController < ApplicationController

    callbacks = MissionControl::Jobs::ApplicationController._process_action_callbacks.map(&:filter)
    assert_includes callbacks, :verify_authenticity_token
  end

  def test_mission_control_jobs_write_requires_authenticity_token
    sign_in @mr_admin

    post "/admin/jobs/applications/placeholder/queues/default/pause"

    assert_redirected_to root_path
  end

  private

  def authenticity_token_from(path)
    get path
    assert_response :success
    token = css_select('meta[name="csrf-token"]').first&.[]("content")
    assert token.present?
    token
  end

  def authenticity_token_from_other_session
    token = nil
    open_session do |other|
      other.get root_path
      token = Nokogiri::HTML(other.response.body).at_css('meta[name="csrf-token"]')&.[]("content")
    end
    assert token.present?
    token
  end

  def session_expired_message
    I18n._("Your session expired. Please try again.")
  end

  def enable_two_factor!(user)
    user.update!(
      otp_secret: "JBSWY3DPEHPK3PXP",
      otp_required_for_login: true,
      last_otp_timestep: nil,
      otp_backup_code_digests: []
    )
  end

  def totp_code_for(user)
    ROTP::TOTP.new(user.otp_secret, issuer: user.totp_issuer).at(Time.now).to_s.rjust(6, "0")
  end
end
