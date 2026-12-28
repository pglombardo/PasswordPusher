# frozen_string_literal: true

require "test_helper"

class Pwpush::Chunked::SessionTest < ActiveSupport::TestCase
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

  test "create stores owner and chunk size on the blob without a second copy of the bytes" do
    session = create_session(byte_size: 16)

    assert session.blob.composed
    assert session.blob.identified
    assert session.blob.analyzed
    assert_nil session.blob.checksum
    assert_equal @user.id.to_s, session.blob.metadata["chunked_user_id"]
    assert_equal 8, session.chunk_size
    assert_equal 0, session.current_offset
    assert_not File.exist?(session.send(:blob_path))
  end

  test "append writes through to the disk service path and tracks offset" do
    session = create_session(byte_size: 16)
    session.append!(offset: 0, io: StringIO.new("abcdefgh"), max_bytes: 8)
    assert_equal 8, session.current_offset
    session.append!(offset: 8, io: StringIO.new("ijklmnop"), max_bytes: 8)
    assert_equal 16, session.current_offset
    assert_equal "abcdefghijklmnop", File.binread(session.send(:blob_path))
  end

  test "append rejects an offset mismatch and reports the current offset" do
    session = create_session(byte_size: 16)
    session.append!(offset: 0, io: StringIO.new("abcdefgh"), max_bytes: 8)

    error = assert_raises(Pwpush::Chunked::Session::OffsetMismatch) do
      session.append!(offset: 0, io: StringIO.new("xxxxxxxx"), max_bytes: 8)
    end
    assert_equal 8, error.current_offset
    assert_equal :conflict, error.status
    assert_equal "abcdefgh", File.binread(session.send(:blob_path))
  end

  test "append refuses more bytes than the declared size" do
    session = create_session(byte_size: 8)
    session.append!(offset: 0, io: StringIO.new("abcdefghXXXX"), max_bytes: 8)
    assert_equal 8, session.current_offset
    assert_equal "abcdefgh", File.binread(session.send(:blob_path))
  end

  test "complete verifies size, checksums without loading the file, and does not duplicate bytes" do
    payload = "abcdefghijklmnop"
    session = create_session(byte_size: payload.bytesize)
    path = session.send(:blob_path)
    session.append!(offset: 0, io: StringIO.new(payload[0, 8]), max_bytes: 8)
    session.append!(offset: 8, io: StringIO.new(payload[8, 8]), max_bytes: 8)

    inode_before = File.stat(path).ino
    result = session.complete!

    assert result[:completed]
    assert_equal payload.bytesize, session.blob.reload.byte_size
    assert_equal OpenSSL::Digest::MD5.file(path).base64digest, session.blob.checksum
    assert File.exist?(path)
    assert_equal inode_before, File.stat(path).ino
    assert_equal payload, File.binread(path)
  end

  test "complete rejects a short upload" do
    session = create_session(byte_size: 16)
    session.append!(offset: 0, io: StringIO.new("abcdefgh"), max_bytes: 8)

    error = assert_raises(Pwpush::Chunked::Session::Error) do
      session.complete!
    end
    assert_includes error.message, "expected size"
  end

  test "abort removes the blob and the on-disk file" do
    session = create_session(byte_size: 8)
    session.append!(offset: 0, io: StringIO.new("abcdefgh"), max_bytes: 8)
    path = session.send(:blob_path)
    signed_id = session.blob.signed_id

    session.abort!

    assert_not File.exist?(path)
    assert_nil ActiveStorage::Blob.find_signed(signed_id)
  end

  test "another user cannot find the session" do
    session = create_session(byte_size: 8)

    error = assert_raises(Pwpush::Chunked::Session::Error) do
      Pwpush::Chunked::Session.find!(session.blob.signed_id, user: @other)
    end
    assert_equal :not_found, error.status
  end

  test "create rejects oversized files" do
    Settings.files.max_file_size = "1KB"

    error = assert_raises(Pwpush::Chunked::Session::Error) do
      create_session(byte_size: 20.kilobytes)
    end
    assert_includes error.message, "too large"
  end

  test "cleanup_stale! purges incomplete uploads older than the retention window" do
    stale = nil
    travel_to 2.days.ago do
      stale = create_session(byte_size: 8)
      stale.append!(offset: 0, io: StringIO.new("abcdefgh"), max_bytes: 8)
    end
    age_on_disk!(stale, 2.days.ago)
    fresh = create_session(byte_size: 8)
    completed = create_session(byte_size: 8)
    completed.append!(offset: 0, io: StringIO.new("abcdefgh"), max_bytes: 8)
    completed.complete!

    Pwpush::Chunked::Session.cleanup_stale!

    assert_nil ActiveStorage::Blob.find_by(id: stale.blob.id)
    assert ActiveStorage::Blob.exists?(fresh.blob.id)
    assert ActiveStorage::Blob.exists?(completed.blob.id)
  end

  test "cleanup_stale! keeps an old blob still receiving chunks" do
    stale = nil
    travel_to 2.days.ago do
      stale = create_session(byte_size: 16)
      stale.append!(offset: 0, io: StringIO.new("abcdefgh"), max_bytes: 8)
    end
    File.utime(Time.current.to_time, Time.current.to_time, stale.send(:blob_path))

    Pwpush::Chunked::Session.cleanup_stale!

    assert ActiveStorage::Blob.exists?(stale.blob.id)
    assert File.exist?(stale.send(:blob_path))
  end

  test "cleanup_stale! removes the lock file of a purged blob" do
    stale = nil
    travel_to 2.days.ago do
      stale = create_session(byte_size: 8)
      stale.append!(offset: 0, io: StringIO.new("abcdefgh"), max_bytes: 8)
    end
    lock_path = stale.send(:lock_path)
    FileUtils.touch(lock_path)
    age_on_disk!(stale, 2.days.ago)

    assert File.exist?(lock_path)

    Pwpush::Chunked::Session.cleanup_stale!

    assert_nil ActiveStorage::Blob.find_by(id: stale.blob.id)
    assert_not File.exist?(lock_path)
  end

  test "cleanup_stale! uses blob created_at when no file exists on disk yet" do
    stale = nil
    travel_to 2.days.ago do
      stale = create_session(byte_size: 8)
    end

    assert_not File.exist?(stale.send(:blob_path))

    Pwpush::Chunked::Session.cleanup_stale!

    assert_nil ActiveStorage::Blob.find_by(id: stale.blob.id)
  end

  test "create enforces a per-user cap on incomplete uploads" do
    Settings.files.max_file_uploads = 2
    create_session(byte_size: 8)
    create_session(byte_size: 8)

    error = assert_raises(Pwpush::Chunked::Session::Error) do
      create_session(byte_size: 8)
    end
    assert_equal :conflict, error.status
  end

  private

  def create_session(byte_size:)
    Pwpush::Chunked::Session.create!(
      user: @user,
      filename: "payload.bin",
      byte_size: byte_size,
      content_type: "application/octet-stream"
    )
  end

  def age_on_disk!(session, time)
    path = session.send(:blob_path)
    stamp = time.to_time
    File.utime(stamp, stamp, path) if File.exist?(path)
    lock = session.send(:lock_path)
    File.utime(stamp, stamp, lock) if File.exist?(lock)
  end
end
