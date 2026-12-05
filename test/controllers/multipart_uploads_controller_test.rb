# frozen_string_literal: true

require "test_helper"

class MultipartUploadsControllerTest < ActionDispatch::IntegrationTest
  setup do
    Settings.enable_file_pushes = true
    @user = users(:luca)
    @other = users(:one)
    @backend = FakeS3Backend.new
    Pwpush::Multipart.backend = @backend
  end

  teardown do
    Pwpush::Multipart.reset_backend!
    Settings.reload!
  end

  def test_anonymous_create_is_rejected
    post multipart_uploads_url, params: valid_create_params, as: :json
    assert_response :unauthorized
  end

  def test_create_is_not_found_when_file_pushes_are_disabled
    Settings.enable_file_pushes = false
    sign_in @user

    post multipart_uploads_url, params: valid_create_params, as: :json
    assert_response :not_found
  end

  def test_create_is_not_found_when_logins_are_disabled
    Settings.disable_logins = true
    sign_in @user

    post multipart_uploads_url, params: valid_create_params, as: :json
    assert_response :not_found
  end

  def test_create_is_not_found_when_storage_is_not_s3
    sign_in @user

    post multipart_uploads_url, params: valid_create_params, as: :json
    assert_response :not_found
  end

  def test_rejects_oversized_create
    Settings.files.max_file_size = "1KB"
    sign_in @user

    with_multipart do
      assert_no_difference -> { ActiveStorage::Blob.count } do
        post multipart_uploads_url, params: valid_create_params(byte_size: 20.kilobytes), as: :json
      end
    end

    assert_response :unprocessable_content
    body = JSON.parse(@response.body)
    assert_includes body["error"], "too large"
  end

  def test_rejects_invalid_byte_size
    sign_in @user

    with_multipart do
      post multipart_uploads_url, params: valid_create_params(byte_size: "nope"), as: :json
    end

    assert_response :unprocessable_content
  end

  def test_create_sign_complete_and_abort
    sign_in @user

    with_multipart do
      assert_difference -> { ActiveStorage::Blob.count }, 1 do
        post multipart_uploads_url, params: valid_create_params, as: :json
      end
      assert_response :created
      created = JSON.parse(@response.body)
      assert created["signed_id"].present?
      assert created["upload_id"].present?
      assert_equal 16.megabytes, created["part_size"]
      assert_equal 2, created["part_count"]
      assert_equal 1, @backend.uploads.size

      post parts_multipart_uploads_url, params: {
        signed_id: created["signed_id"],
        part_numbers: [1, 2]
      }, as: :json
      assert_response :success
      signed = JSON.parse(@response.body)
      assert_equal 2, signed["parts"].size
      assert signed["parts"][0]["url"].include?("partNumber=1")
      assert_equal 2, @backend.signed_parts.size

      @backend.next_content_length = 20.megabytes
      post complete_multipart_uploads_url, params: {
        signed_id: created["signed_id"],
        parts: [
          {part_number: 1, etag: "etag-1"},
          {part_number: 2, etag: "etag-2"}
        ]
      }, as: :json
      assert_response :success
      completed = JSON.parse(@response.body)
      assert_equal created["signed_id"], completed["signed_id"]
      assert completed["completed"]
      assert_equal 1, @backend.completed.size
      assert_equal "etag-1", @backend.completed.first[:parts].first[:etag]
    end
  end

  def test_abort_removes_the_blob_and_backend_upload
    sign_in @user

    with_multipart do
      post multipart_uploads_url, params: valid_create_params, as: :json
      created = JSON.parse(@response.body)
      signed_id = created["signed_id"]

      post abort_multipart_uploads_url, params: {signed_id: signed_id}, as: :json
      assert_response :no_content
      assert_equal 1, @backend.aborted.size
      assert_nil ActiveStorage::Blob.find_signed(signed_id)
    end
  end

  def test_complete_rejects_incomplete_parts
    sign_in @user

    with_multipart do
      post multipart_uploads_url, params: valid_create_params, as: :json
      created = JSON.parse(@response.body)

      post complete_multipart_uploads_url, params: {
        signed_id: created["signed_id"],
        parts: [{part_number: 1, etag: "only-one"}]
      }, as: :json
    end

    assert_response :unprocessable_content
    assert_equal 0, @backend.completed.size
  end

  def test_another_user_cannot_sign_parts
    sign_in @user

    created = nil
    with_multipart do
      post multipart_uploads_url, params: valid_create_params, as: :json
      created = JSON.parse(@response.body)
    end

    sign_out @user
    sign_in @other

    with_multipart do
      post parts_multipart_uploads_url, params: {
        signed_id: created["signed_id"],
        part_numbers: [1]
      }, as: :json
    end

    assert_response :not_found
    assert_equal 0, @backend.signed_parts.size
  end

  def test_another_user_cannot_abort_the_upload
    sign_in @user

    created = nil
    with_multipart do
      post multipart_uploads_url, params: valid_create_params, as: :json
      created = JSON.parse(@response.body)
    end

    sign_out @user
    sign_in @other

    with_multipart do
      post abort_multipart_uploads_url, params: {signed_id: created["signed_id"]}, as: :json
    end

    assert_response :not_found
    assert_equal 0, @backend.aborted.size
    assert ActiveStorage::Blob.find_signed(created["signed_id"])
  end

  def test_create_is_rate_limited_per_user
    sign_in @user

    with_multipart do
      30.times do
        post multipart_uploads_url, params: valid_create_params, as: :json
        assert_response :created
      end

      post multipart_uploads_url, params: valid_create_params, as: :json
    end

    assert_response :too_many_requests
    body = JSON.parse(@response.body)
    assert_match(/Too many requests/, body["error"])
  end

  def test_another_user_cannot_complete_the_upload
    sign_in @user

    created = nil
    with_multipart do
      post multipart_uploads_url, params: valid_create_params, as: :json
      created = JSON.parse(@response.body)
    end

    sign_out @user
    sign_in @other

    with_multipart do
      post complete_multipart_uploads_url, params: {
        signed_id: created["signed_id"],
        parts: [
          {part_number: 1, etag: "etag-1"},
          {part_number: 2, etag: "etag-2"}
        ]
      }, as: :json
    end

    assert_response :not_found
    assert_equal 0, @backend.completed.size
  end

  def test_file_form_includes_multipart_config_when_available
    sign_in @user

    with_multipart do
      get new_push_path(tab: "files")
    end

    assert_response :success
    assert_includes @response.body, 'data-multi-upload-multipart-enabled-value="true"'
    assert_includes @response.body, "/pfb/multipart_uploads"
    assert_includes @response.body, "Cancel upload"
  end

  def test_file_form_keeps_existing_path_when_multipart_is_unavailable
    sign_in @user
    get new_push_path(tab: "files")
    assert_response :success
    assert_includes @response.body, 'data-multi-upload-multipart-enabled-value="false"'
  end

  private

  def with_multipart(&)
    Pwpush::Multipart.stub(:available?, true, &)
  end

  def valid_create_params(byte_size: 20.megabytes)
    {
      filename: "payload.bin",
      byte_size: byte_size,
      content_type: "application/octet-stream"
    }
  end
end
