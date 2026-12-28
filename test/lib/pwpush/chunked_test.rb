# frozen_string_literal: true

require "test_helper"

class Pwpush::ChunkedTest < ActiveSupport::TestCase
  setup do
    Settings.enable_file_pushes = true
    Settings.disable_logins = false
  end

  teardown do
    Pwpush::Chunked.reset_chunk_size!
    Settings.reload!
  end

  test "available on disk storage when file pushes and logins are enabled" do
    assert Pwpush::Chunked.disk_service?
    assert Pwpush::Chunked.available?
  end

  test "unavailable when file pushes are disabled" do
    Settings.enable_file_pushes = false
    assert_not Pwpush::Chunked.available?
  end

  test "unavailable when logins are disabled" do
    Settings.disable_logins = true
    assert_not Pwpush::Chunked.available?
  end

  test "unavailable when active storage is not disk" do
    Pwpush::Chunked.stub(:disk_service?, false) do
      assert_not Pwpush::Chunked.available?
    end
  end

  test "default chunk size is 16MB" do
    assert_equal 16.megabytes, Pwpush::Chunked::DEFAULT_CHUNK_SIZE
    assert_equal 16.megabytes, Pwpush::Chunked.chunk_size_bytes
  end

  test "chunk size can be stubbed for tests and reset" do
    Pwpush::Chunked.chunk_size_bytes = 64
    assert_equal 64, Pwpush::Chunked.chunk_size_bytes
    Pwpush::Chunked.reset_chunk_size!
    assert_equal 16.megabytes, Pwpush::Chunked.chunk_size_bytes
  end

  test "filters signed_id from logs" do
    filtered = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
      .filter("signed_id" => "keep-secret")

    assert_equal "[FILTERED]", filtered["signed_id"]
  end

  test "chunked_blob? detects metadata keys" do
    blob = ActiveStorage::Blob.create_and_upload!(
      io: StringIO.new("x"),
      filename: "plain.txt",
      content_type: "text/plain"
    )
    assert_not Pwpush::Chunked.chunked_blob?(blob)

    blob.metadata[Pwpush::Chunked::USER_METADATA_KEY] = "1"
    assert Pwpush::Chunked.chunked_blob?(blob)
  end
end
