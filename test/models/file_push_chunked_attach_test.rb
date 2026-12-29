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

  test "attaches every completed chunked file from concurrent sessions" do
    alpha = create_completed_session(complete: true, filename: "alpha.bin", payload: "aaaaaaaa")
    beta = create_completed_session(complete: true, filename: "beta.bin", payload: "bbbbbbbb")
    push = Push.new(kind: :file, user: @user, payload: "note")
    push.files.attach([alpha.blob.signed_id, beta.blob.signed_id])

    assert push.valid?
    assert push.save
    assert_equal 2, push.files.count
    names = push.files.map { |file| file.filename.to_s }
    assert_includes names, "alpha.bin"
    assert_includes names, "beta.bin"
    downloaded = push.files.map(&:download).sort
    assert_equal ["aaaaaaaa", "bbbbbbbb"], downloaded
  end

  test "the files cap counts several completed chunked files" do
    Settings.files.max_file_uploads = 1
    alpha = create_completed_session(complete: true, filename: "alpha.bin", payload: "aaaaaaaa")
    beta = create_completed_session(complete: true, filename: "beta.bin", payload: "bbbbbbbb")

    over = Push.new(kind: :file, user: @user, payload: "note")
    over.files.attach([alpha.blob.signed_id, beta.blob.signed_id])
    assert_not over.valid?
    assert over.errors[:files].any? { |msg| msg.include?("up to") }

    Settings.files.max_file_uploads = 2
    allowed = Push.new(kind: :file, user: @user, payload: "note")
    allowed.files.attach([alpha.blob.signed_id, beta.blob.signed_id])
    assert allowed.valid?
    assert allowed.save
    assert_equal 2, allowed.files.count
  end

  private

  def create_completed_session(complete:, filename: "payload.bin", payload: "abcdefgh")
    session = Pwpush::Chunked::Session.create!(
      user: @user,
      filename: filename,
      byte_size: payload.bytesize,
      content_type: "application/octet-stream"
    )
    session.append!(offset: 0, io: StringIO.new(payload), max_bytes: 8)
    session.complete! if complete
    session
  end
end
