# frozen_string_literal: true

require "test_helper"

class FilePushDisableLoginsTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  setup do
    Settings.enable_file_pushes = true
    Settings.disable_logins = false
    Rails.application.reload_routes!
    @luca = users(:luca)
  end

  teardown do
    Settings.reload!
    Rails.application.reload_routes!
  end

  def test_existing_file_push_can_be_viewed_when_logins_are_disabled
    push = create_file_push

    Settings.disable_logins = true
    sign_out :user

    get push_path(push)
    assert_response :success
    assert_select "p", text: /The following message has been sent to you along with the files below/
    download_link = css_select("a.list-group-item.list-group-item-action").first
    assert download_link
    assert_includes download_link.text, "monkey.png"
  end

  def test_existing_file_push_file_can_be_downloaded_when_logins_are_disabled
    push = create_file_push

    Settings.disable_logins = true
    sign_out :user

    get push_path(push)
    assert_response :success

    href = css_select("a.list-group-item.list-group-item-action").first["href"]
    assert href.present?

    uri = URI.parse(href)
    path = uri.query.present? ? "#{uri.path}?#{uri.query}" : uri.path
    get path
    assert_includes [200, 302], @response.status
  end

  def test_preliminary_and_preview_are_readable_when_logins_are_disabled
    push = create_file_push(retrieval_step: true)

    Settings.disable_logins = true
    sign_out :user

    get preview_push_path(push)
    assert_response :success
    assert_select "h2", "Push Created"

    get print_preview_push_path(push)
    assert_response :success

    get preliminary_push_path(push)
    assert_response :success
    assert_select "a", "Click Here to Proceed"
  end

  def test_passphrase_flow_works_when_logins_are_disabled
    push = create_file_push(passphrase: "asdf")

    Settings.disable_logins = true
    sign_out :user

    get push_path(push)
    assert_redirected_to passphrase_push_path(push)

    follow_redirect!
    assert_response :success

    post access_push_path(push), params: {passphrase: "asdf"}
    assert_response :redirect
    follow_redirect!
    assert_response :success
    assert_select "p", text: /The following message has been sent to you along with the files below/
  end

  def test_json_show_of_existing_file_push_works_when_logins_are_disabled
    push = create_file_push

    Settings.disable_logins = true
    sign_out :user

    get "/p/#{push.url_token}.json"
    assert_response :success

    body = JSON.parse(@response.body)
    assert_equal "Message", body["payload"]
    assert_equal 1, body["files"].size
    assert_equal "monkey.png", body["files"].first["filename"]
    assert body["files"].first["url"].present?

    get "/api/v2/pushes/#{push.url_token}"
    assert_response :success
    v2 = JSON.parse(@response.body)
    assert_equal "Message", v2["payload"]
    assert_equal "monkey.png", v2["files"].first["filename"]
  end

  def test_preview_still_requires_login_when_logins_are_enabled
    push = create_file_push
    sign_out :user

    get preview_push_path(push)
    assert_redirected_to new_user_session_path
  end

  def test_web_create_is_still_rejected_when_logins_are_disabled
    Settings.disable_logins = true
    Rails.application.reload_routes!
    sign_in @luca

    assert_no_difference -> { Push.file.count } do
      post pushes_path, params: {
        push: {
          kind: "file",
          payload: "Message",
          files: [fixture_file_upload("monkey.png", "image/jpeg")]
        }
      }
    end

    assert_redirected_to new_push_path(tab: "text")
    assert_equal I18n._("File pushes are unavailable while logins are disabled."), flash[:notice]
  end

  def test_api_v1_create_is_still_rejected_when_logins_are_disabled
    Settings.disable_logins = true
    Rails.application.reload_routes!

    assert_no_difference -> { Push.file.count } do
      post file_pushes_path(format: :json),
        params: {
          file_push: {
            payload: "Message",
            files: [fixture_file_upload("monkey.png", "image/jpeg")]
          }
        },
        headers: {"X-User-Email": @luca.email, "X-User-Token": api_token_for(@luca)}
    end

    assert_response :unprocessable_content
    body = JSON.parse(@response.body)
    assert_includes body["kind"], I18n._("File pushes are unavailable while logins are disabled.")
  end

  def test_api_v2_create_is_still_rejected_when_logins_are_disabled
    Settings.disable_logins = true
    Rails.application.reload_routes!

    assert_no_difference -> { Push.file.count } do
      post "/api/v2/pushes",
        params: {
          push: {
            kind: "file",
            payload: "Message",
            files: [fixture_file_upload("monkey.png", "image/jpeg")]
          }
        },
        headers: {
          "Authorization" => "Bearer #{api_token_for(@luca)}",
          "Accept" => "application/json"
        }
    end

    assert_response :unprocessable_content
    body = JSON.parse(@response.body)
    assert_includes body["kind"], I18n._("File pushes are unavailable while logins are disabled.")
  end

  def test_logins_enabled_create_and_anonymous_view_are_unchanged
    sign_in @luca

    get new_push_path(tab: "files")
    assert_response :success

    assert_difference -> { Push.file.count }, 1 do
      post pushes_path, params: {
        push: {
          kind: "file",
          payload: "Message",
          files: [fixture_file_upload("monkey.png", "image/jpeg")]
        }
      }
    end
    assert_response :redirect
    follow_redirect!
    assert_response :success
    assert_select "h2", "Push Created"

    show_url = request.url.sub("/preview", "")
    sign_out :user

    get show_url
    assert_response :success
    assert_select "a.list-group-item.list-group-item-action", text: /monkey.png/
  end

  def test_enable_file_pushes_false_still_blocks_viewing
    push = create_file_push

    Settings.enable_file_pushes = false
    Settings.disable_logins = true
    sign_out :user

    get push_path(push)
    assert_redirected_to root_path
    assert_equal I18n._("File pushes are disabled."), flash[:notice]
  end

  def test_edit_remains_blocked_when_logins_are_disabled
    push = create_file_push

    Settings.disable_logins = true
    sign_in @luca

    get edit_push_path(push)
    assert_redirected_to new_push_path(tab: "text")
    assert_equal I18n._("File pushes are unavailable while logins are disabled."), flash[:notice]
  end

  private

  def create_file_push(attrs = {})
    push = Push.create!(
      {
        kind: "file",
        payload: "Message",
        user: @luca
      }.merge(attrs)
    )
    push.files.attach(fixture_file_upload("monkey.png", "image/jpeg"))
    push
  end
end
