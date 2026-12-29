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

  test "two sessions for the same user accept interleaved chunks" do
    alpha = create_session(byte_size: 16, filename: "alpha.bin")
    beta = create_session(byte_size: 16, filename: "beta.bin")

    alpha_first = alpha.append!(offset: 0, io: StringIO.new("aaaaaaaa"), max_bytes: 8)
    beta_first = beta.append!(offset: 0, io: StringIO.new("bbbbbbbb"), max_bytes: 8)
    alpha_second = alpha.append!(offset: 8, io: StringIO.new("AAAAAAAA"), max_bytes: 8)
    beta_second = beta.append!(offset: 8, io: StringIO.new("BBBBBBBB"), max_bytes: 8)

    assert_equal "aaaaaaaaAAAAAAAA", File.binread(alpha.send(:blob_path))
    assert_equal "bbbbbbbbBBBBBBBB", File.binread(beta.send(:blob_path))
    assert_equal alpha.blob.id, ActiveStorage::Blob.find_signed(alpha_second[:signed_id], purpose: :chunked_upload).id
    assert_equal beta.blob.id, ActiveStorage::Blob.find_signed(beta_second[:signed_id], purpose: :chunked_upload).id
    assert_not_equal alpha_first[:signed_id], beta_first[:signed_id]
    assert_nil ActiveStorage::Blob.find_signed(alpha_second[:signed_id])
    assert_nil ActiveStorage::Blob.find_signed(beta_second[:signed_id])
  end

  test "a refreshed token from one session does not address another session's blob" do
    alpha = create_session(byte_size: 16, filename: "alpha.bin")
    beta = create_session(byte_size: 16, filename: "beta.bin")
    token_a = alpha.append!(offset: 0, io: StringIO.new("aaaaaaaa"), max_bytes: 8)[:signed_id]
    beta.append!(offset: 0, io: StringIO.new("bbbbbbbb"), max_bytes: 8)

    found = Pwpush::Chunked::Session.find!(token_a, user: @user)
    assert_equal alpha.blob.id, found.blob.id
    assert_not_equal beta.blob.id, found.blob.id
    assert_equal "aaaaaaaa", File.binread(alpha.send(:blob_path))
    assert_equal "bbbbbbbb", File.binread(beta.send(:blob_path))

    error = assert_raises(Pwpush::Chunked::Session::OffsetMismatch) do
      found.append!(offset: 0, io: StringIO.new("xxxxxxxx"), max_bytes: 8)
    end
    assert_equal 8, error.current_offset
    assert_equal "bbbbbbbb", File.binread(beta.send(:blob_path))
  end

  test "aborting one session leaves the other session's bytes intact" do
    alpha = create_session(byte_size: 16, filename: "alpha.bin")
    beta = create_session(byte_size: 16, filename: "beta.bin")
    alpha.append!(offset: 0, io: StringIO.new("aaaaaaaa"), max_bytes: 8)
    beta.append!(offset: 0, io: StringIO.new("bbbbbbbb"), max_bytes: 8)
    alpha_path = alpha.send(:blob_path)
    beta_path = beta.send(:blob_path)

    alpha.abort!

    assert_not File.exist?(alpha_path)
    assert_nil ActiveStorage::Blob.find_by(id: alpha.blob.id)
    assert File.exist?(beta_path)
    assert_equal "bbbbbbbb", File.binread(beta_path)
    beta.append!(offset: 8, io: StringIO.new("BBBBBBBB"), max_bytes: 8)
    result = beta.complete!
    assert result[:completed]
    assert_equal "bbbbbbbbBBBBBBBB", File.binread(beta_path)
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

  test "append rejects extra bytes past the copy limit" do
    session = create_session(byte_size: 8)
    path = session.send(:blob_path)

    error = assert_raises(Pwpush::Chunked::Session::Error) do
      session.append!(offset: 0, io: StringIO.new("abcdefghXXXX"), max_bytes: 8)
    end
    assert_equal :content_too_large, error.status
    assert_not File.exist?(path)
    assert_equal 0, session.current_offset
  end

  test "append truncates back to the previous size when a later chunk overflows" do
    session = create_session(byte_size: 16)
    session.append!(offset: 0, io: StringIO.new("abcdefgh"), max_bytes: 8)
    path = session.send(:blob_path)

    error = assert_raises(Pwpush::Chunked::Session::Error) do
      session.append!(offset: 8, io: StringIO.new("ijklmnopXXXX"), max_bytes: 8)
    end
    assert_equal :content_too_large, error.status
    assert_equal "abcdefgh", File.binread(path)
    assert_equal 8, session.current_offset
  end

  test "append rejects an empty chunk while bytes remain" do
    session = create_session(byte_size: 8)
    path = session.send(:blob_path)

    error = assert_raises(Pwpush::Chunked::Session::Error) do
      session.append!(offset: 0, io: StringIO.new(""), max_bytes: 8)
    end
    assert_equal :unprocessable_content, error.status
    assert_not File.exist?(path)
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
    signed_id = session.upload_signed_id

    session.abort!

    assert_not File.exist?(path)
    assert_nil ActiveStorage::Blob.find_signed(signed_id, purpose: :chunked_upload)
  end

  test "abort after attach returns conflict and keeps the bytes" do
    session = create_session(byte_size: 8)
    session.append!(offset: 0, io: StringIO.new("abcdefgh"), max_bytes: 8)
    session.complete!
    path = session.send(:blob_path)
    bytes = File.binread(path)

    push = Push.new(kind: :file, user: @user, payload: "note")
    push.files.attach(session.blob)
    assert push.save
    assert session.blob.attachments.exists?

    error = assert_raises(Pwpush::Chunked::Session::Error) do
      session.abort!
    end
    assert_equal :conflict, error.status
    assert_equal "This upload has already been attached.", error.message
    assert File.exist?(path)
    assert_equal bytes, File.binread(path)
    assert ActiveStorage::Blob.exists?(session.blob.id)
    assert push.reload.files.attached?
  end

  test "find! requires the upload-only signed id" do
    session = create_session(byte_size: 8)

    error = assert_raises(Pwpush::Chunked::Session::Error) do
      Pwpush::Chunked::Session.find!(session.blob.signed_id, user: @user)
    end
    assert_equal :not_found, error.status

    found = Pwpush::Chunked::Session.find!(session.upload_signed_id, user: @user)
    assert_equal session.blob.id, found.blob.id
  end

  test "another user cannot find the session" do
    session = create_session(byte_size: 8)

    error = assert_raises(Pwpush::Chunked::Session::Error) do
      Pwpush::Chunked::Session.find!(session.upload_signed_id, user: @other)
    end
    assert_equal :not_found, error.status
  end

  test "owner? requires a user id and stored owner metadata" do
    session = create_session(byte_size: 8)
    assert_not Pwpush::Chunked::Session.new(blob: session.blob, user: nil).owner?
  end

  test "chunk_size clamps stored metadata to the current maximum" do
    session = create_session(byte_size: 8)
    session.blob.update!(metadata: session.blob.metadata.merge("chunked_chunk_size" => "64"))

    assert_equal 8, session.chunk_size
  end

  test "create falls back to octet-stream for an invalid content type" do
    session = Pwpush::Chunked::Session.create!(
      user: @user,
      filename: "payload.bin",
      byte_size: 8,
      content_type: "not a type"
    )
    assert_equal "application/octet-stream", session.blob.content_type
  end

  test "complete returns an attachable signed id" do
    session = create_session(byte_size: 8)
    session.append!(offset: 0, io: StringIO.new("abcdefgh"), max_bytes: 8)
    result = session.complete!

    assert ActiveStorage::Blob.find_signed(result[:signed_id])
    assert_nil ActiveStorage::Blob.find_signed(result[:signed_id], purpose: :chunked_upload)
  end

  test "append returns a fresh chunked_upload token and not an attachable blob id" do
    session = create_session(byte_size: 16)
    original = session.upload_signed_id
    result = nil

    travel_to 12.hours.from_now do
      result = session.append!(offset: 0, io: StringIO.new("abcdefgh"), max_bytes: 8)
    end

    refreshed = result[:signed_id]
    assert_not_equal original, refreshed
    found = ActiveStorage::Blob.find_signed(refreshed, purpose: :chunked_upload)
    assert_equal session.blob.id, found.id
    assert_nil ActiveStorage::Blob.find_signed(refreshed)
  end

  test "a refreshed token remains usable after the original expires" do
    session = create_session(byte_size: 16)
    original = session.upload_signed_id
    refreshed = nil

    travel_to 12.hours.from_now do
      refreshed = session.append!(offset: 0, io: StringIO.new("abcdefgh"), max_bytes: 8)[:signed_id]
      assert Pwpush::Chunked::Session.find!(original, user: @user)
    end

    travel_to 25.hours.from_now do
      error = assert_raises(Pwpush::Chunked::Session::Error) do
        Pwpush::Chunked::Session.find!(original, user: @user)
      end
      assert_equal :not_found, error.status

      found = Pwpush::Chunked::Session.find!(refreshed, user: @user)
      found.append!(offset: 8, io: StringIO.new("ijklmnop"), max_bytes: 8)
      assert_equal 16, found.current_offset
    end
  end

  test "complete records the sniffed mime type" do
    payload = "\x89PNG\r\n\x1a\n" + ("x" * 8)
    session = create_session(byte_size: payload.bytesize)
    session.append!(offset: 0, io: StringIO.new(payload[0, 8]), max_bytes: 8)
    session.append!(offset: 8, io: StringIO.new(payload[8, 8]), max_bytes: 8)
    session.complete!

    assert_equal "image/png", session.blob.reload.content_type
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

  test "incomplete cap counts uploads older than the retention window" do
    Settings.files.max_file_uploads = 1
    travel_to 2.days.ago do
      create_session(byte_size: 8)
    end

    error = assert_raises(Pwpush::Chunked::Session::Error) do
      create_session(byte_size: 8)
    end
    assert_equal :conflict, error.status
  end

  test "cleanup_stale! does not purge an attached incomplete blob" do
    stale = nil
    travel_to 2.days.ago do
      stale = create_session(byte_size: 8)
      stale.append!(offset: 0, io: StringIO.new("abcdefgh"), max_bytes: 8)
    end
    age_on_disk!(stale, 2.days.ago)
    path = stale.send(:blob_path)
    bytes = File.binread(path)

    push = Push.create!(kind: :file, payload: "note", user: @user)
    ActiveStorage::Attachment.create!(name: "files", record: push, blob: stale.blob)
    stale.blob.reload
    assert stale.blob.attachments.exists?

    Pwpush::Chunked::Session.cleanup_stale!

    assert ActiveStorage::Blob.exists?(stale.blob.id)
    assert File.exist?(path)
    assert_equal bytes, File.binread(path)
  end

  test "cleanup_stale! skips a blob whose lock is held" do
    stale = nil
    travel_to 2.days.ago do
      stale = create_session(byte_size: 8)
      stale.append!(offset: 0, io: StringIO.new("abcdefgh"), max_bytes: 8)
    end
    age_on_disk!(stale, 2.days.ago)
    lock_path = stale.send(:lock_path)
    FileUtils.mkdir_p(File.dirname(lock_path))

    File.open(lock_path, File::CREAT | File::RDWR) do |lock|
      lock.flock(File::LOCK_EX)
      Pwpush::Chunked::Session.cleanup_stale!
      assert ActiveStorage::Blob.exists?(stale.blob.id)
    end
  end

  private

  def create_session(byte_size:, filename: "payload.bin")
    Pwpush::Chunked::Session.create!(
      user: @user,
      filename: filename,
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
