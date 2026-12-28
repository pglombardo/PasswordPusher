# frozen_string_literal: true

require "test_helper"

class RackAttackChunkedLiveTest < ActionDispatch::IntegrationTest
  setup do
    Settings.enable_file_pushes = true
    @user = users(:luca)
    @previous_enabled = Rack::Attack.enabled
    Rack::Attack.enabled = true
    Rack::Attack.cache.store.clear
    Rack::Attack.throttle("test/generic/ip", limit: 1, period: 1.minute) do |req|
      next unless req.put? && req.path == "/pfb/chunked_uploads/chunks"

      req.ip unless Rack::Attack.skip_ip_throttle?(req)
    end
  end

  teardown do
    Rack::Attack.throttles.delete("test/generic/ip")
    Rack::Attack.cache.store.clear
    Rack::Attack.enabled = @previous_enabled
    Settings.reload!
  end

  test "authenticated chunk PUTs skip the generic IP throttle" do
    sign_in @user

    2.times do
      put chunks_chunked_uploads_url, headers: chunk_headers
      assert_not_equal 429, @response.status
    end
  end

  test "unauthenticated chunk PUTs stay on the generic IP throttle" do
    put chunks_chunked_uploads_url, headers: chunk_headers
    put chunks_chunked_uploads_url, headers: chunk_headers
    assert_response :too_many_requests
  end

  test "stale session cookies stay on the generic IP throttle" do
    sign_in @user
    sign_out @user

    put chunks_chunked_uploads_url, headers: chunk_headers
    put chunks_chunked_uploads_url, headers: chunk_headers
    assert_response :too_many_requests
  end

  test "chunk PUTs stay on the generic IP throttle when chunked uploads are unavailable" do
    sign_in @user
    Pwpush::Chunked.stub(:available?, false) do
      put chunks_chunked_uploads_url, headers: chunk_headers
      put chunks_chunked_uploads_url, headers: chunk_headers
      assert_response :too_many_requests
    end
  end

  private

  def chunk_headers
    {
      "Content-Type" => "application/octet-stream",
      "Accept" => "application/json",
      "Upload-Offset" => "0"
    }
  end
end
