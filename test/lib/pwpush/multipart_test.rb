# frozen_string_literal: true

require "test_helper"

class Pwpush::MultipartTest < ActiveSupport::TestCase
  teardown do
    Settings.reload!
    Pwpush::Multipart.reset_backend!
  end

  test "multipart is unavailable on the disk test service" do
    assert_not Pwpush::Multipart.available?
    assert_not Pwpush::Multipart.s3_service?
  end

  test "s3 storage names include minio and amazon" do
    assert_includes Pwpush::Multipart::S3_SERVICE_NAMES, "minio"
    assert_includes Pwpush::Multipart::S3_SERVICE_NAMES, "amazon"
    assert_not_includes Pwpush::Multipart::S3_SERVICE_NAMES, "local"
    assert_not_includes Pwpush::Multipart::S3_SERVICE_NAMES, "google"
    assert_not_includes Pwpush::Multipart::S3_SERVICE_NAMES, "microsoft"
  end

  test "default part size is 16MB" do
    assert_equal 16.megabytes, Pwpush::Multipart.part_size_bytes
  end

  test "default concurrency is 4" do
    assert_equal 4, Pwpush::Multipart.concurrency
  end

  test "part size below 10MB raises" do
    Settings.files.multipart_part_size = "5MB"
    error = assert_raises(ArgumentError) { Pwpush::Multipart.part_size_bytes }
    assert_includes error.message, "multipart_part_size"
  end

  test "invalid part size raises" do
    Settings.files.multipart_part_size = "10MBB"
    assert_raises(ArgumentError) { Pwpush::Multipart.part_size_bytes }
  end

  test "concurrency out of range raises" do
    Settings.files.multipart_concurrency = 0
    assert_raises(ArgumentError) { Pwpush::Multipart.concurrency }

    Settings.files.multipart_concurrency = 99
    assert_raises(ArgumentError) { Pwpush::Multipart.concurrency }
  end

  test "part_size_for grows so 100GB stays within 10000 parts" do
    Settings.files.multipart_part_size = "10MB"
    size = Pwpush::Multipart.part_size_for(100.gigabytes)
    assert size >= 10.megabytes
    assert_operator Pwpush::Multipart.part_count_for(100.gigabytes, size), :<=, 10_000
  end

  test "files smaller than the part size use one part" do
    assert_equal 1, Pwpush::Multipart.part_count_for(1.megabyte, 16.megabytes)
  end
end
