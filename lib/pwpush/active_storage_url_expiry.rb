# frozen_string_literal: true

module Pwpush
  # Prepends ActiveStorage::Blob#url and #service_url_for_direct_upload
  # (activestorage/app/models/active_storage/blob.rb, activestorage 8.1.4.1)
  # so signed URL lifetime comes from Settings on each call. Applied from
  # config.to_prepare onto the live engine constant (same reason as
  # DirectUploadsProtection: isolate_namespace + eager load). Calls super.
  # Re-check on Rails upgrades.
  module ActiveStorageUrlExpiry
    def url(expires_in: Pwpush::FileLimits.blob_url_expires_in, **options)
      super
    end

    def service_url_for_direct_upload(expires_in: Pwpush::FileLimits.direct_upload_url_expires_in)
      super
    end
  end
end
