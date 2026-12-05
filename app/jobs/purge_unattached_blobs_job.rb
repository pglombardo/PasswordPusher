# frozen_string_literal: true

class PurgeUnattachedBlobsJob < ApplicationJob
  queue_as :default

  def perform
    Rails.logger.info "Starting purge of unattached Active Storage blobs..."
    count = UnattachedBlobPurge.call
    Rails.logger.info "Completed purge of unattached Active Storage blobs (#{count} enqueued)"
  end
end
