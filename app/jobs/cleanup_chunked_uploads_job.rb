# frozen_string_literal: true

# Purges abandoned in-progress local-disk chunked uploads so they cannot sit
# on disk until the generic unattached-blob retention (2 days). Completes are
# left for UnattachedBlobPurge if the user never attaches the blob to a push.
class CleanupChunkedUploadsJob < ApplicationJob
  queue_as :default

  def perform
    return unless Settings.enable_file_pushes

    count = Pwpush::Chunked::Session.cleanup_stale!
    Rails.logger.info "Cleaned up #{count} stale chunked upload(s)"
  end
end
