# frozen_string_literal: true

require "test_helper"

class UnattachedBlobPurgeTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    Settings.enable_file_pushes = true
  end

  teardown do
    Settings.reload!
  end

  test "purges unattached blobs older than the retention window" do
    old_blob = nil
    travel_to 3.days.ago do
      old_blob = create_blob("old.txt")
    end
    fresh_blob = create_blob("fresh.txt")

    perform_enqueued_jobs only: PurgeUnattachedBlobJob do
      UnattachedBlobPurge.call
    end

    assert_not ActiveStorage::Blob.exists?(old_blob.id)
    assert ActiveStorage::Blob.exists?(fresh_blob.id)
  end

  test "keeps unattached blobs newer than the retention window" do
    fresh_blob = create_blob("fresh.txt")

    perform_enqueued_jobs only: PurgeUnattachedBlobJob do
      UnattachedBlobPurge.call
    end

    assert ActiveStorage::Blob.exists?(fresh_blob.id)
  end

  test "never purges attached blobs even when older than the window" do
    attached_blob = nil
    travel_to 3.days.ago do
      attached_blob = create_blob("attached.txt")
    end

    push = Push.create!(kind: :file, payload: "note")
    push.files.attach(attached_blob)

    perform_enqueued_jobs only: PurgeUnattachedBlobJob do
      UnattachedBlobPurge.call
    end

    assert ActiveStorage::Blob.exists?(attached_blob.id)
    assert push.reload.files.attached?
  end

  test "discards the job when the blob has already been deleted" do
    blob = create_blob("gone.txt")
    PurgeUnattachedBlobJob.perform_later(blob)
    # Blob#delete only removes the file on the service; drop the record so
    # Active Job cannot deserialize the GlobalID argument.
    ActiveStorage::Blob.where(id: blob.id).delete_all

    assert_nothing_raised do
      perform_enqueued_jobs only: PurgeUnattachedBlobJob
    end
  end

  test "does not purge a blob that is attached after selection and before perform" do
    blob = nil
    travel_to 3.days.ago do
      blob = create_blob("race.txt")
    end

    UnattachedBlobPurge.call

    push = Push.create!(kind: :file, payload: "note")
    push.files.attach(blob)

    perform_enqueued_jobs only: PurgeUnattachedBlobJob

    assert ActiveStorage::Blob.exists?(blob.id)
    assert push.reload.files.attached?
  end

  test "job enqueues the same purge as the service" do
    old_blob = nil
    travel_to 3.days.ago do
      old_blob = create_blob("job-old.txt")
    end

    perform_enqueued_jobs only: PurgeUnattachedBlobJob do
      PurgeUnattachedBlobsJob.perform_now
    end

    assert_not ActiveStorage::Blob.exists?(old_blob.id)
  end

  test "recurring schedule runs daily" do
    config = YAML.load_file(Rails.root.join("config/recurring.yml"))

    assert_equal "every day at 2am", config.dig("production", "purge_unattached_blobs", "schedule")
    assert_equal "every day at 2am", config.dig("development", "purge_unattached_blobs", "schedule")
    assert_equal "PurgeUnattachedBlobsJob", config.dig("production", "purge_unattached_blobs", "class")
  end

  test "removes leftover chunked lock files for stale unattached blobs" do
    session = nil
    travel_to 3.days.ago do
      session = Pwpush::Chunked::Session.create!(
        user: users(:luca),
        filename: "stale.bin",
        byte_size: 8,
        content_type: "application/octet-stream"
      )
      session.append!(offset: 0, io: StringIO.new("abcdefgh"), max_bytes: 8)
    end
    lock_path = session.send(:lock_path)
    FileUtils.touch(lock_path)
    assert File.exist?(lock_path)

    UnattachedBlobPurge.call

    assert_not File.exist?(lock_path)
  end

  test "retention window is longer than the default direct upload URL lifetime" do
    assert 1.hour < UnattachedBlobPurge::RETENTION_PERIOD
    assert 2.days <= UnattachedBlobPurge::RETENTION_PERIOD
  end

  private

  def create_blob(filename)
    ActiveStorage::Blob.create_and_upload!(
      io: StringIO.new("blob-#{filename}"),
      filename: filename,
      content_type: "text/plain"
    )
  end
end
