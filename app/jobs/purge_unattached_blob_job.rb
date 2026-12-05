# frozen_string_literal: true

# Purges one blob only if it is still unattached at perform time.
# Uses ActiveStorage::Blob#attachments / #purge
# (activestorage/app/models/active_storage/blob.rb, activestorage 8.1.4.1).
# Re-check on Rails upgrades.
class PurgeUnattachedBlobJob < ApplicationJob
  queue_as :default

  # If the blob record is already gone, Active Job raises
  # DeserializationError before perform, so the blank guard below never
  # runs. Discard the job instead of failing the queue.
  discard_on ActiveJob::DeserializationError

  def perform(blob)
    return if blob.blank?

    blob.purge if blob.attachments.none?
  end
end
