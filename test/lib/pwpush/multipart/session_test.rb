# frozen_string_literal: true

require "test_helper"

class Pwpush::Multipart::SessionTest < ActiveSupport::TestCase
  setup do
    Settings.enable_file_pushes = true
    @user = users(:luca)
    @backend = FakeS3Backend.new
    Pwpush::Multipart.backend = @backend
  end

  teardown do
    Pwpush::Multipart.reset_backend!
    Settings.reload!
  end

  test "create stores owner and part size on the blob" do
    with_multipart do
      session = Pwpush::Multipart::Session.create!(
        user: @user,
        filename: "secret.bin",
        byte_size: 20.megabytes,
        content_type: "application/octet-stream"
      )

      assert session.blob.composed
      assert session.blob.identified
      assert session.blob.analyzed
      assert_nil session.blob.checksum
      assert_equal @user.id.to_s, session.blob.metadata["multipart_user_id"]
      assert_equal 16.megabytes, session.part_size
      assert_equal 2, session.expected_part_count
      assert @backend.uploads.key?(session.upload_id)
    end
  end

  test "sign_parts rejects too many part numbers at once" do
    with_multipart do
      session = Pwpush::Multipart::Session.create!(
        user: @user,
        filename: "secret.bin",
        byte_size: 20.megabytes,
        content_type: "application/octet-stream"
      )

      error = assert_raises(Pwpush::Multipart::Session::Error) do
        session.sign_parts((1..33).to_a)
      end
      assert_includes error.message, "Too many parts"
    end
  end

  test "sign_parts rejects out of range part numbers" do
    with_multipart do
      session = Pwpush::Multipart::Session.create!(
        user: @user,
        filename: "secret.bin",
        byte_size: 20.megabytes,
        content_type: "application/octet-stream"
      )

      error = assert_raises(Pwpush::Multipart::Session::Error) do
        session.sign_parts([3])
      end
      assert_equal :unprocessable_content, error.status
    end
  end

  test "create rejects a blank filename" do
    with_multipart do
      error = assert_raises(Pwpush::Multipart::Session::Error) do
        Pwpush::Multipart::Session.create!(
          user: @user,
          filename: "   ",
          byte_size: 20.megabytes,
          content_type: "application/octet-stream"
        )
      end
      assert_includes error.message, "filename"
    end
  end

  test "complete is idempotent when the object already exists" do
    with_multipart do
      session = Pwpush::Multipart::Session.create!(
        user: @user,
        filename: "secret.bin",
        byte_size: 20.megabytes,
        content_type: "application/octet-stream"
      )
      parts = [
        {part_number: 1, etag: "a"},
        {part_number: 2, etag: "b"}
      ]
      session.complete!(parts)
      session.complete!(parts)
      assert_equal 1, @backend.completed.size
    end
  end

  private

  def with_multipart(&)
    Pwpush::Multipart.stub(:available?, true, &)
  end
end
