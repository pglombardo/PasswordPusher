# frozen_string_literal: true

require "test_helper"

class ActiveStorage::DirectUploadsControllerTest < ActionDispatch::IntegrationTest
  setup do
    Settings.enable_file_pushes = true
    Settings.disable_logins = false
    Settings.allow_anonymous = true
    @user = users(:luca)
  end

  teardown do
    Settings.reload!
  end

  def test_anonymous_create_is_rejected_when_login_is_required
    assert_no_difference -> { ActiveStorage::Blob.count } do
      post rails_direct_uploads_url, params: blob_params(byte_size: 100), as: :json
    end

    assert_response :unauthorized
  end

  def test_rejects_reserved_blob_metadata_keys
    sign_in @user

    %w[chunked_user_id multipart_upload_id].each do |key|
      assert_no_difference -> { ActiveStorage::Blob.count } do
        post rails_direct_uploads_url, params: blob_params(byte_size: 100).deep_merge(
          blob: {metadata: {key => "1"}}
        ), as: :json
      end

      assert_response :unprocessable_content
      assert_equal "Invalid blob metadata.", JSON.parse(@response.body)["error"]
    end
  end

  def test_signed_in_create_succeeds_when_login_is_required
    sign_in @user

    assert_difference -> { ActiveStorage::Blob.count }, 1 do
      post rails_direct_uploads_url, params: blob_params(byte_size: 100), as: :json
    end

    assert_response :success
    body = JSON.parse(@response.body)
    assert body["signed_id"].present?
    assert body["direct_upload"]["url"].present?
  end

  def test_anonymous_create_is_rejected_when_file_pushes_are_disabled
    Settings.enable_file_pushes = false

    assert_no_difference -> { ActiveStorage::Blob.count } do
      post rails_direct_uploads_url, params: blob_params(byte_size: 100), as: :json
    end

    assert_response :not_found
    assert_equal "File pushes are disabled.", JSON.parse(@response.body)["error"]
  end

  def test_signed_in_create_is_rejected_when_file_pushes_are_disabled
    Settings.enable_file_pushes = false
    sign_in @user

    assert_no_difference -> { ActiveStorage::Blob.count } do
      post rails_direct_uploads_url, params: blob_params(byte_size: 100), as: :json
    end

    assert_response :not_found
    assert_equal "File pushes are disabled.", JSON.parse(@response.body)["error"]
  end

  def test_signed_in_create_is_rejected_when_logins_are_disabled
    Settings.disable_logins = true
    sign_in @user

    assert_no_difference -> { ActiveStorage::Blob.count } do
      post rails_direct_uploads_url, params: blob_params(byte_size: 100), as: :json
    end

    assert_response :not_found
  end

  def test_allow_anonymous_does_not_open_direct_uploads
    Settings.allow_anonymous = true
    Settings.enable_file_pushes = true

    assert_no_difference -> { ActiveStorage::Blob.count } do
      post rails_direct_uploads_url, params: blob_params(byte_size: 100), as: :json
    end

    assert_response :unauthorized
  end

  def test_api_token_without_a_session_is_rejected
    assert_no_difference -> { ActiveStorage::Blob.count } do
      post rails_direct_uploads_url,
        params: blob_params(byte_size: 100),
        as: :json,
        headers: {
          "X-User-Email" => @user.email,
          "X-User-Token" => api_token_for(@user)
        }
    end

    assert_response :unauthorized
  end

  def test_anonymous_create_is_rejected_after_eager_load
    Rails.application.eager_load!

    assert_no_difference -> { ActiveStorage::Blob.count } do
      post rails_direct_uploads_url, params: blob_params(byte_size: 100), as: :json
    end

    assert_response :unauthorized
  end

  def test_anonymous_create_succeeds_when_login_is_not_required
    Pwpush::FilePushPolicy.stub(:creation_requires_login?, false) do
      assert_difference -> { ActiveStorage::Blob.count }, 1 do
        post rails_direct_uploads_url, params: blob_params(byte_size: 100), as: :json
      end
    end

    assert_response :success
    assert JSON.parse(@response.body)["direct_upload"]["url"].present?
  end

  def test_public_gateway_rejects_create_even_when_signed_in
    ENV["PWP_PUBLIC_GATEWAY"] = "true"
    sign_in @user

    assert_no_difference -> { ActiveStorage::Blob.count } do
      post rails_direct_uploads_url, params: blob_params(byte_size: 100), as: :json
    end

    assert_response :not_found
  ensure
    ENV.delete("PWP_PUBLIC_GATEWAY")
  end

  def test_rejects_oversized_direct_upload_blob_create
    Settings.files.max_file_size = "1KB"
    sign_in @user

    assert_no_difference -> { ActiveStorage::Blob.count } do
      post rails_direct_uploads_url, params: blob_params(byte_size: 20.kilobytes), as: :json
    end

    assert_response :unprocessable_content
    body = JSON.parse(@response.body)
    assert_includes body["error"], "too large"
    assert_includes body["error"], "1KB"
  end

  def test_allows_direct_upload_blob_create_under_the_limit
    Settings.files.max_file_size = "1MB"
    sign_in @user

    assert_difference -> { ActiveStorage::Blob.count }, 1 do
      post rails_direct_uploads_url, params: blob_params(byte_size: 100), as: :json
    end

    assert_response :success
    body = JSON.parse(@response.body)
    assert body["direct_upload"]["url"].present?
  end

  def test_direct_upload_url_uses_configured_expiry
    Settings.files.direct_upload_urls_expire_in = "90 minutes"
    sign_in @user

    post rails_direct_uploads_url, params: blob_params(byte_size: 100), as: :json
    assert_response :success

    blob = ActiveStorage::Blob.last
    captured = nil
    blob.service.stub :url_for_direct_upload, ->(*_args, **kwargs) {
      captured = kwargs[:expires_in]
      "https://example.test/upload"
    } do
      blob.service_url_for_direct_upload
    end

    assert_equal 90.minutes, captured
  end

  def test_download_url_uses_configured_expiry
    Settings.files.blob_urls_expire_in = "12 minutes"

    blob = ActiveStorage::Blob.create_and_upload!(
      io: StringIO.new("hello"),
      filename: "hello.txt",
      content_type: "text/plain"
    )

    captured = nil
    blob.service.stub :url, ->(*_args, **kwargs) {
      captured = kwargs[:expires_in]
      "https://example.test/download"
    } do
      blob.url
    end

    assert_equal 12.minutes, captured
  end

  def test_rails_blob_url_honors_configured_download_expiry
    Settings.files.blob_urls_expire_in = "10 minutes"
    assert_equal 10.minutes, ActiveStorage.urls_expire_in

    blob = ActiveStorage::Blob.create_and_upload!(
      io: StringIO.new("hello"),
      filename: "hello.txt",
      content_type: "text/plain"
    )

    path = rails_blob_path(blob, only_path: true)

    travel 6.minutes do
      get path
      assert_response :redirect
    end

    travel 11.minutes do
      get path
      assert_response :not_found
    end
  end

  def test_blob_redirect_does_not_require_login
    blob = ActiveStorage::Blob.create_and_upload!(
      io: StringIO.new("recipient-file"),
      filename: "note.txt",
      content_type: "text/plain"
    )

    get rails_blob_path(blob, only_path: true)
    assert_response :redirect
  end

  def test_disk_put_accepts_token_from_authorized_create
    sign_in @user
    data = "hello file"

    post rails_direct_uploads_url, params: blob_params(byte_size: data.bytesize, data: data), as: :json
    assert_response :success

    body = JSON.parse(@response.body)
    uri = URI.parse(body["direct_upload"]["url"])
    path = uri.query.present? ? "#{uri.path}?#{uri.query}" : uri.path

    put path, params: data, headers: body["direct_upload"]["headers"]
    assert_response :no_content
  end

  def test_disk_put_rejects_an_invalid_token
    put "/pfb/disk/not-a-real-token", params: "x"
    assert_response :not_found
  end

  def test_create_is_rate_limited
    sign_in @user

    30.times do
      post rails_direct_uploads_url, params: blob_params(byte_size: 100), as: :json
      assert_response :success
    end

    post rails_direct_uploads_url, params: blob_params(byte_size: 100), as: :json
    assert_response :too_many_requests
    body = JSON.parse(@response.body)
    assert_match(/Too many requests/, body["error"])
  end

  def test_csrf_is_required_when_forgery_protection_is_enabled
    with_forgery_protection do
      sign_in @user

      assert_no_difference -> { ActiveStorage::Blob.count } do
        post rails_direct_uploads_url, params: blob_params(byte_size: 100), as: :json
      end

      assert_response :unprocessable_content
    end
  end

  def test_csrf_token_allows_create_when_forgery_protection_is_enabled
    with_forgery_protection do
      sign_in @user
      get new_push_path(tab: "files")
      assert_response :success

      token = css_select('meta[name="csrf-token"]').first["content"]
      assert token.present?

      assert_difference -> { ActiveStorage::Blob.count }, 1 do
        post rails_direct_uploads_url,
          params: blob_params(byte_size: 100),
          as: :json,
          headers: {"X-CSRF-Token" => token}
      end

      assert_response :success
    end
  end

  def test_direct_upload_signed_id_can_be_attached_to_a_file_push
    sign_in @user
    data = "direct-upload-bytes"

    post rails_direct_uploads_url, params: blob_params(byte_size: data.bytesize, data: data), as: :json
    assert_response :success
    signed_id = JSON.parse(@response.body)["signed_id"]

    uri = URI.parse(JSON.parse(@response.body)["direct_upload"]["url"])
    path = uri.query.present? ? "#{uri.path}?#{uri.query}" : uri.path
    put path, params: data, headers: JSON.parse(@response.body)["direct_upload"]["headers"]
    assert_response :no_content

    assert_difference -> { Push.count }, 1 do
      post pushes_path, params: {
        push: {
          kind: "file",
          payload: "Message",
          files: [signed_id]
        }
      }
    end
    assert_response :redirect

    push = Push.order(:created_at).last
    assert push.files.attached?
    assert_equal "payload.bin", push.files.first.filename.to_s
  end

  private

  def blob_params(byte_size:, data: "x")
    {
      blob: {
        filename: "payload.bin",
        byte_size: byte_size,
        checksum: Digest::MD5.base64digest(data),
        content_type: "application/octet-stream"
      }
    }
  end

  def with_forgery_protection
    controllers = [
      ActionController::Base,
      ActiveStorage::BaseController,
      ActiveStorage::DirectUploadsController
    ]
    previous = controllers.to_h { |controller| [controller, controller.allow_forgery_protection] }
    controllers.each { |controller| controller.allow_forgery_protection = true }
    yield
  ensure
    previous.each { |controller, value| controller.allow_forgery_protection = value }
  end
end
