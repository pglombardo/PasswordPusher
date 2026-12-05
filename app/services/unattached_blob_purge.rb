# frozen_string_literal: true

# Purges Active Storage blobs that were never attached to a record, after a
# retention window long enough for in-progress uploads to finish.
#
# Direct-upload PUT URLs expire in Settings.files.direct_upload_urls_expire_in
# (default 1 hour). Multipart uploads create an unattached blob at start and
# attach it when the push is saved, which can take longer for large files.
# Two days is comfortably beyond those flows. The first run after deploying
# this may enqueue a backlog of old unattached blobs.
class UnattachedBlobPurge
  RETENTION_PERIOD = 2.days

  def self.call
    new.call
  end

  def call
    count = 0
    scope.find_each do |blob|
      blob.purge_later
      count += 1
    end
    count
  end

  def scope
    ActiveStorage::Blob.unattached.where("active_storage_blobs.created_at < ?", RETENTION_PERIOD.ago)
  end
end
