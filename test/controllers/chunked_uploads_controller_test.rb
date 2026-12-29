# frozen_string_literal: true

require "test_helper"

class ChunkedUploadsControllerTest < ActionDispatch::IntegrationTest
  setup do
    Settings.enable_file_pushes = true
    @user = users(:luca)
    @other = users(:one)
    Pwpush::Chunked.chunk_size_bytes = 8
  end

  teardown do
    Pwpush::Chunked.reset_chunk_size!
    Settings.reload!
  end

  def test_anonymous_create_is_rejected
    post chunked_uploads_url, params: valid_create_params, as: :json
    assert_response :unauthorized
  end

  def test_create_is_not_found_when_file_pushes_are_disabled
    Settings.enable_file_pushes = false
    sign_in @user

    post chunked_uploads_url, params: valid_create_params, as: :json
    assert_response :not_found
  end

  def test_create_is_not_found_when_logins_are_disabled
    Settings.disable_logins = true
    sign_in @user

    post chunked_uploads_url, params: valid_create_params, as: :json
    assert_response :not_found
  end

  def test_create_is_not_found_when_storage_is_not_disk
    sign_in @user

    Pwpush::Chunked.stub(:available?, false) do
      post chunked_uploads_url, params: valid_create_params, as: :json
    end

    assert_response :not_found
  end

  def test_rejects_oversized_create
    Settings.files.max_file_size = "1KB"
    sign_in @user

    assert_no_difference -> { ActiveStorage::Blob.count } do
      post chunked_uploads_url, params: valid_create_params(byte_size: 20.kilobytes), as: :json
    end

    assert_response :unprocessable_content
    body = JSON.parse(@response.body)
    assert_includes body["error"], "too large"
  end

  def test_rejects_invalid_byte_size
    sign_in @user

    post chunked_uploads_url, params: valid_create_params(byte_size: "nope"), as: :json
    assert_response :unprocessable_content
  end

  def test_create_append_status_complete_and_abort
    sign_in @user
    payload = "abcdefghijklmnop"

    assert_difference -> { ActiveStorage::Blob.count }, 1 do
      post chunked_uploads_url, params: valid_create_params(byte_size: payload.bytesize), as: :json
    end
    assert_response :created
    created = JSON.parse(@response.body)
    assert created["signed_id"].present?
    assert_equal 8, created["chunk_size"]
    assert_equal 0, created["offset"]

    put_chunk(created["signed_id"], 0, payload[0, 8])
    assert_response :success
    assert_equal 8, JSON.parse(@response.body)["offset"]

    get chunked_upload_url, headers: signed_id_headers(created["signed_id"])
    assert_response :success
    assert_equal 8, JSON.parse(@response.body)["offset"]

    put_chunk(created["signed_id"], 8, payload[8, 8])
    assert_response :success
    assert_equal 16, JSON.parse(@response.body)["offset"]

    post complete_chunked_uploads_url, params: {signed_id: created["signed_id"]}, as: :json
    assert_response :success
    completed = JSON.parse(@response.body)
    assert completed["completed"]
    assert_not_equal created["signed_id"], completed["signed_id"]
    blob = ActiveStorage::Blob.find_signed(completed["signed_id"])
    assert_equal payload.bytesize, blob.byte_size
    assert_equal payload, blob.download
    assert_nil ActiveStorage::Blob.find_signed(created["signed_id"])
    assert_nil ActiveStorage::Blob.find_signed(completed["signed_id"], purpose: :chunked_upload)
  end

  def test_show_rejects_query_string_signed_id
    sign_in @user
    post chunked_uploads_url, params: valid_create_params, as: :json
    signed_id = JSON.parse(@response.body)["signed_id"]

    get chunked_upload_url, params: {signed_id: signed_id}, as: :json
    assert_response :not_found

    get chunked_upload_url, headers: signed_id_headers(signed_id)
    assert_response :success
  end

  def test_resume_after_offset_mismatch
    sign_in @user
    payload = "abcdefgh"

    post chunked_uploads_url, params: valid_create_params(byte_size: payload.bytesize), as: :json
    signed_id = JSON.parse(@response.body)["signed_id"]
    put_chunk(signed_id, 0, payload)
    assert_response :success

    put_chunk(signed_id, 0, payload)
    assert_response :conflict
    body = JSON.parse(@response.body)
    assert_equal payload.bytesize, body["offset"]

    post complete_chunked_uploads_url, params: {signed_id: signed_id}, as: :json
    assert_response :success
  end

  def test_abort_removes_the_blob
    sign_in @user

    post chunked_uploads_url, params: valid_create_params, as: :json
    signed_id = JSON.parse(@response.body)["signed_id"]
    put_chunk(signed_id, 0, "abcdefgh")

    post abort_chunked_uploads_url, params: {signed_id: signed_id}, as: :json
    assert_response :no_content
    assert_nil ActiveStorage::Blob.find_signed(signed_id, purpose: :chunked_upload)
  end

  def test_interleaved_sessions_keep_refreshed_tokens_on_their_own_blobs
    sign_in @user
    alpha = create_upload(filename: "alpha.bin", byte_size: 16)
    beta = create_upload(filename: "beta.bin", byte_size: 16)
    assert_not_equal alpha["signed_id"], beta["signed_id"]

    put_chunk(alpha["signed_id"], 0, "aaaaaaaa")
    assert_response :success
    alpha_token = JSON.parse(@response.body)["signed_id"]
    put_chunk(beta["signed_id"], 0, "bbbbbbbb")
    assert_response :success
    beta_token = JSON.parse(@response.body)["signed_id"]
    assert_not_equal alpha_token, beta_token

    put_chunk(alpha_token, 0, "xxxxxxxx")
    assert_response :conflict
    assert_equal 8, JSON.parse(@response.body)["offset"]
    assert_equal "bbbbbbbb", File.binread(blob_path_for(beta_token))

    put_chunk(alpha_token, 8, "AAAAAAAA")
    assert_response :success
    alpha_token = JSON.parse(@response.body)["signed_id"]
    put_chunk(beta_token, 8, "BBBBBBBB")
    assert_response :success
    beta_token = JSON.parse(@response.body)["signed_id"]

    assert_equal "aaaaaaaaAAAAAAAA", File.binread(blob_path_for(alpha_token))
    assert_equal "bbbbbbbbBBBBBBBB", File.binread(blob_path_for(beta_token))
    assert_equal blob_for(alpha_token).id, blob_for(alpha["signed_id"]).id
    assert_equal blob_for(beta_token).id, blob_for(beta["signed_id"]).id
    assert_not_equal blob_for(alpha_token).id, blob_for(beta_token).id
    assert_nil ActiveStorage::Blob.find_signed(alpha_token)
    assert_nil ActiveStorage::Blob.find_signed(beta_token)
  end

  def test_incomplete_cap_allows_several_in_flight_sessions_up_to_the_limit
    Settings.files.max_file_uploads = 2
    sign_in @user

    first = create_upload(filename: "one.bin", byte_size: 8)
    second = create_upload(filename: "two.bin", byte_size: 8)
    put_chunk(first["signed_id"], 0, "aaaaaaaa")
    put_chunk(second["signed_id"], 0, "bbbbbbbb")

    post chunked_uploads_url, params: valid_create_params(filename: "three.bin"), as: :json
    assert_response :conflict

    post complete_chunked_uploads_url, params: {signed_id: first["signed_id"]}, as: :json
    assert_response :success
    post complete_chunked_uploads_url, params: {signed_id: second["signed_id"]}, as: :json
    assert_response :success
  end

  def test_aborting_one_session_leaves_the_other_intact
    sign_in @user
    alpha = create_upload(filename: "alpha.bin", byte_size: 16)
    beta = create_upload(filename: "beta.bin", byte_size: 16)
    put_chunk(alpha["signed_id"], 0, "aaaaaaaa")
    put_chunk(beta["signed_id"], 0, "bbbbbbbb")
    beta_token = JSON.parse(@response.body)["signed_id"]
    beta_path = blob_path_for(beta_token)

    post abort_chunked_uploads_url, params: {signed_id: alpha["signed_id"]}, as: :json
    assert_response :no_content
    assert_nil ActiveStorage::Blob.find_signed(alpha["signed_id"], purpose: :chunked_upload)
    assert File.exist?(beta_path)
    assert_equal "bbbbbbbb", File.binread(beta_path)

    put_chunk(beta_token, 8, "BBBBBBBB")
    assert_response :success
    post complete_chunked_uploads_url, params: {signed_id: beta_token}, as: :json
    assert_response :success
    completed = JSON.parse(@response.body)
    blob = ActiveStorage::Blob.find_signed(completed["signed_id"])
    assert_equal "bbbbbbbbBBBBBBBB", blob.download
  end

  def test_completing_two_sessions_attaches_every_file_to_a_push
    sign_in @user
    alpha = create_upload(filename: "alpha.bin", byte_size: 8)
    beta = create_upload(filename: "beta.bin", byte_size: 8)
    put_chunk(alpha["signed_id"], 0, "aaaaaaaa")
    put_chunk(beta["signed_id"], 0, "bbbbbbbb")

    post complete_chunked_uploads_url, params: {signed_id: alpha["signed_id"]}, as: :json
    alpha_blob_id = JSON.parse(@response.body)["signed_id"]
    post complete_chunked_uploads_url, params: {signed_id: beta["signed_id"]}, as: :json
    beta_blob_id = JSON.parse(@response.body)["signed_id"]

    push = Push.new(kind: :file, user: @user, payload: "note")
    push.files.attach([alpha_blob_id, beta_blob_id])
    assert push.save
    assert_equal 2, push.files.count
    names = push.files.map { |file| file.filename.to_s }
    assert_includes names, "alpha.bin"
    assert_includes names, "beta.bin"
  end

  def test_abort_after_attach_returns_conflict_and_keeps_the_bytes
    sign_in @user

    post chunked_uploads_url, params: valid_create_params, as: :json
    signed_id = JSON.parse(@response.body)["signed_id"]
    put_chunk(signed_id, 0, "abcdefgh")
    post complete_chunked_uploads_url, params: {signed_id: signed_id}, as: :json
    assert_response :success
    completed_id = JSON.parse(@response.body)["signed_id"]

    blob = ActiveStorage::Blob.find_signed(completed_id)
    path = ActiveStorage::Blob.service.path_for(blob.key)
    bytes = File.binread(path)

    push = Push.new(kind: :file, user: @user, payload: "note")
    push.files.attach(blob)
    assert push.save

    post abort_chunked_uploads_url, params: {signed_id: signed_id}, as: :json
    assert_response :conflict
    assert_equal "This upload has already been attached.", JSON.parse(@response.body)["error"]
    assert File.exist?(path)
    assert_equal bytes, File.binread(path)
    assert ActiveStorage::Blob.exists?(blob.id)
  end

  def test_another_user_cannot_append_or_abort
    sign_in @user
    post chunked_uploads_url, params: valid_create_params, as: :json
    signed_id = JSON.parse(@response.body)["signed_id"]

    sign_out @user
    sign_in @other

    put_chunk(signed_id, 0, "abcdefgh")
    assert_response :not_found

    post abort_chunked_uploads_url, params: {signed_id: signed_id}, as: :json
    assert_response :not_found

    assert ActiveStorage::Blob.find_signed(signed_id, purpose: :chunked_upload)
  end

  def test_another_user_cannot_complete_or_read_status
    sign_in @user
    post chunked_uploads_url, params: valid_create_params, as: :json
    signed_id = JSON.parse(@response.body)["signed_id"]
    put_chunk(signed_id, 0, "abcdefgh")

    sign_out @user
    sign_in @other

    get chunked_upload_url, headers: signed_id_headers(signed_id)
    assert_response :not_found

    post complete_chunked_uploads_url, params: {signed_id: signed_id}, as: :json
    assert_response :not_found
  end

  def test_rejects_an_empty_chunk
    sign_in @user
    post chunked_uploads_url, params: valid_create_params, as: :json
    signed_id = JSON.parse(@response.body)["signed_id"]
    blob = ActiveStorage::Blob.find_signed(signed_id, purpose: :chunked_upload)
    path = ActiveStorage::Blob.service.path_for(blob.key)

    put_chunk(signed_id, 0, "")
    assert_response :unprocessable_content
    assert_not File.exist?(path)
  end

  def test_rejects_a_chunk_larger_than_chunk_size
    sign_in @user
    post chunked_uploads_url, params: valid_create_params(byte_size: 64), as: :json
    signed_id = JSON.parse(@response.body)["signed_id"]

    put_chunk(signed_id, 0, "a" * 16)
    assert_response :content_too_large
  end

  def test_chunk_response_returns_a_fresh_upload_token
    sign_in @user
    post chunked_uploads_url, params: valid_create_params(byte_size: 16), as: :json
    original = JSON.parse(@response.body)["signed_id"]

    travel 1.second
    put_chunk(original, 0, "abcdefgh")
    assert_response :success
    refreshed = JSON.parse(@response.body)["signed_id"]

    assert_not_equal original, refreshed
    assert ActiveStorage::Blob.find_signed(refreshed, purpose: :chunked_upload)
    assert_nil ActiveStorage::Blob.find_signed(refreshed)

    put_chunk(refreshed, 8, "ijklmnop")
    assert_response :success
    assert_equal 16, JSON.parse(@response.body)["offset"]
  end

  def test_original_upload_token_still_works_for_later_chunks
    sign_in @user
    post chunked_uploads_url, params: valid_create_params(byte_size: 16), as: :json
    original = JSON.parse(@response.body)["signed_id"]

    put_chunk(original, 0, "abcdefgh")
    assert_response :success
    put_chunk(original, 8, "ijklmnop")
    assert_response :success
    assert_equal 16, JSON.parse(@response.body)["offset"]
  end

  def test_chunked_upload_js_adopts_refreshed_signed_ids
    source = Rails.root.join("app/javascript/chunked_upload.js").read

    assert_includes source, "adoptSignedId"
    assert_match(/session\.signed_id = signedId/, source)
    assert_includes source, "result.signed_id"
  end

  def test_create_is_rate_limited_per_user
    Settings.files.max_file_uploads = 50
    sign_in @user

    30.times do
      post chunked_uploads_url, params: valid_create_params, as: :json
      assert_response :created
    end

    post chunked_uploads_url, params: valid_create_params, as: :json
    assert_response :too_many_requests
    body = JSON.parse(@response.body)
    assert_match(/Too many requests/, body["error"])
  end

  def test_csrf_is_required_when_forgery_protection_is_enabled
    with_forgery_protection do
      sign_in @user

      assert_no_difference -> { ActiveStorage::Blob.count } do
        post chunked_uploads_url, params: valid_create_params, as: :json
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
        post chunked_uploads_url,
          params: valid_create_params,
          as: :json,
          headers: {"X-CSRF-Token" => token}
      end

      assert_response :created
    end
  end

  def test_file_form_includes_chunked_config_when_available
    sign_in @user
    get new_push_path(tab: "files")
    assert_response :success
    assert_includes @response.body, 'data-multi-upload-chunked-enabled-value="true"'
    assert_includes @response.body, "/pfb/chunked_uploads"
    assert_includes @response.body, "Pause"
    assert_includes @response.body, "Resume"
  end

  def test_file_form_hides_chunked_when_unavailable
    sign_in @user
    Pwpush::Chunked.stub(:available?, false) do
      get new_push_path(tab: "files")
    end
    assert_response :success
    assert_includes @response.body, 'data-multi-upload-chunked-enabled-value="false"'
  end

  def test_multipart_endpoints_are_unchanged_on_disk
    sign_in @user
    post multipart_uploads_url, params: valid_create_params, as: :json
    assert_response :not_found
  end

  private

  def signed_id_headers(signed_id)
    {
      "Accept" => "application/json",
      "X-Pwp-Signed-Id" => signed_id
    }
  end

  def put_chunk(signed_id, offset, data)
    put chunks_chunked_uploads_url,
      params: data,
      headers: {
        "Content-Type" => "application/octet-stream",
        "Accept" => "application/json",
        "Upload-Offset" => offset.to_s,
        "X-Pwp-Signed-Id" => signed_id
      }
  end

  def valid_create_params(byte_size: 8, filename: "payload.bin")
    {
      filename: filename,
      byte_size: byte_size,
      content_type: "application/octet-stream"
    }
  end

  def create_upload(filename:, byte_size:)
    post chunked_uploads_url, params: valid_create_params(filename: filename, byte_size: byte_size), as: :json
    assert_response :created
    JSON.parse(@response.body)
  end

  def blob_for(signed_id)
    ActiveStorage::Blob.find_signed(signed_id, purpose: :chunked_upload)
  end

  def blob_path_for(signed_id)
    ActiveStorage::Blob.service.path_for(blob_for(signed_id).key)
  end

  def with_forgery_protection
    controllers = [ActionController::Base, ChunkedUploadsController]
    previous = controllers.to_h { |controller| [controller, controller.allow_forgery_protection] }
    controllers.each { |controller| controller.allow_forgery_protection = true }
    yield
  ensure
    previous.each { |controller, value| controller.allow_forgery_protection = value }
  end
end
