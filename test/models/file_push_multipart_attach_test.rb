# frozen_string_literal: true

require "test_helper"

class FilePushMultipartAttachTest < ActiveSupport::TestCase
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

  test "rejects attaching a multipart blob that is not completed" do
    with_multipart do
      session = Pwpush::Multipart::Session.create!(
        user: @user,
        filename: "secret.bin",
        byte_size: 20.megabytes,
        content_type: "application/octet-stream"
      )
      push = Push.new(kind: :file, user: @user)
      push.files.attach(session.blob.signed_id)

      assert_not push.valid?
      assert push.errors[:files].any? { |msg| msg.include?("incomplete") }
    end
  end

  test "rejects attaching a completed multipart blob for another user" do
    with_multipart do
      session = Pwpush::Multipart::Session.create!(
        user: @user,
        filename: "secret.bin",
        byte_size: 20.megabytes,
        content_type: "application/octet-stream"
      )
      @backend.next_content_length = session.blob.byte_size
      session.complete!(
        [
          {part_number: 1, etag: "a"},
          {part_number: 2, etag: "b"}
        ]
      )

      push = Push.new(kind: :file, user: @other)
      push.files.attach(session.blob.signed_id)

      assert_not push.valid?
      assert push.errors[:files].any? { |msg| msg.include?("incomplete") }
    end
  end

  test "attaches a completed multipart blob for the owner" do
    with_multipart do
      session = Pwpush::Multipart::Session.create!(
        user: @user,
        filename: "secret.bin",
        byte_size: 20.megabytes,
        content_type: "application/octet-stream"
      )
      @backend.next_content_length = session.blob.byte_size
      session.complete!(
        [
          {part_number: 1, etag: "a"},
          {part_number: 2, etag: "b"}
        ]
      )

      push = Push.new(kind: :file, user: @user)
      push.files.attach(session.blob.signed_id)

      assert push.valid?
      assert push.save
    end
  end

  private

  def with_multipart(&)
    Pwpush::Multipart.stub(:available?, true, &)
  end
end
