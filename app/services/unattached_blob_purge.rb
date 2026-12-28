# frozen_string_literal: true

# Purges Active Storage blobs that were never attached to a record, after a
# retention window long enough for in-progress uploads to finish.
#
# Uses ActiveStorage::Blob.unattached (activestorage/app/models/active_storage/blob.rb,
# activestorage 8.1.4.1) with created_at older than RETENTION_PERIOD. Direct-upload
# PUT URLs expire in Settings.files.direct_upload_urls_expire_in (default 1 hour).
# Multipart uploads create an unattached blob at start and attach it when the
# push is saved, which can take longer for large files. Two days is comfortably
# beyond those flows. The first run after deploying this may enqueue a backlog
# of old unattached blobs. Re-check on Rails upgrades.
class UnattachedBlobPurge
  RETENTION_PERIOD = 2.days

  def self.call
    new.call
  end

  def call
    count = 0
    scope.find_each do |blob|
      next unless blob.attachments.none?

      remove_chunked_lock_file(blob)
      PurgeUnattachedBlobJob.perform_later(blob)
      count += 1
    end
    count
  end

  def scope
    ActiveStorage::Blob.unattached.where("active_storage_blobs.created_at < ?", RETENTION_PERIOD.ago)
  end

  def remove_chunked_lock_file(blob)
    return unless Pwpush::Chunked.chunked_blob?(blob)

    path = Pwpush::Chunked::Session.disk_blob_path(blob)
    FileUtils.rm_f("#{path}.lock") if path
  rescue
    nil
  end
end
