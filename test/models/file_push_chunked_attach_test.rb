# frozen_string_literal: true

require "test_helper"

class FilePushChunkedAttachTest < ActiveSupport::TestCase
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

  test "rejects attaching a chunked blob that is not completed" do
    session = create_completed_session(complete: false)
    push = Push.new(kind: :file, user: @user)
    push.files.attach(session.blob.signed_id)

    assert_not push.valid?
    assert push.errors[:files].any? { |msg| msg.include?("incomplete") }
  end

  test "rejects attaching a completed chunked blob for another user" do
    session = create_completed_session(complete: true)
    push = Push.new(kind: :file, user: @other)
    push.files.attach(session.blob.signed_id)

    assert_not push.valid?
    assert push.errors[:files].any? { |msg| msg.include?("incomplete") }
  end

  test "attaches a completed chunked blob for the owner" do
    session = create_completed_session(complete: true)
    push = Push.new(kind: :file, user: @user, payload: "note")
    push.files.attach(session.blob.signed_id)

    assert push.valid?
    assert push.save
    assert_equal "payload.bin", push.files.first.filename.to_s
    assert_equal "abcdefgh", push.files.first.download
  end

  test "rejects attaching two files when only one is completed" do
    done = create_completed_session(complete: true)
    pending = create_completed_session(complete: false)
    push = Push.new(kind: :file, user: @user, payload: "note")
    push.files.attach([done.blob.signed_id, pending.blob.signed_id])

    assert_not push.valid?
    assert push.errors[:files].any? { |msg| msg.include?("incomplete") }
  end

  private

  def create_completed_session(complete:)
    session = Pwpush::Chunked::Session.create!(
      user: @user,
      filename: "payload.bin",
      byte_size: 8,
      content_type: "application/octet-stream"
    )
    session.append!(offset: 0, io: StringIO.new("abcdefgh"), max_bytes: 8)
    session.complete! if complete
    session
  end
end
