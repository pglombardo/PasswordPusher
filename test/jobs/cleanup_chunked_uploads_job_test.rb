# frozen_string_literal: true

require "test_helper"

class CleanupChunkedUploadsJobTest < ActiveSupport::TestCase
  setup do
    Settings.enable_file_pushes = true
    @user = users(:luca)
    Pwpush::Chunked.chunk_size_bytes = 8
  end

  teardown do
    Pwpush::Chunked.reset_chunk_size!
    Settings.reload!
  end

  test "purges stale incomplete uploads" do
    stale = nil
    travel_to 2.days.ago do
      stale = Pwpush::Chunked::Session.create!(
        user: @user,
        filename: "old.bin",
        byte_size: 8,
        content_type: "application/octet-stream"
      )
      stale.append!(offset: 0, io: StringIO.new("abcdefgh"), max_bytes: 8)
    end
    path = stale.send(:blob_path)
    stamp = 2.days.ago.to_time
    File.utime(stamp, stamp, path) if File.exist?(path)

    CleanupChunkedUploadsJob.perform_now

    assert_nil ActiveStorage::Blob.find_by(id: stale.blob.id)
  end

  test "recurring schedule runs hourly" do
    config = YAML.load_file(Rails.root.join("config/recurring.yml"))

    assert_equal "every hour", config.dig("production", "cleanup_chunked_uploads", "schedule")
    assert_equal "every hour", config.dig("development", "cleanup_chunked_uploads", "schedule")
    assert_equal "CleanupChunkedUploadsJob", config.dig("production", "cleanup_chunked_uploads", "class")
  end
end
