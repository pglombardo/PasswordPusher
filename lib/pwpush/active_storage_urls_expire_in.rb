# frozen_string_literal: true

module Pwpush
  # Prepends ActiveStorage.urls_expire_in (activestorage/lib/active_storage.rb
  # mattr_accessor :urls_expire_in, activestorage 8.1.4.1), which
  # rails_blob_url / rails_storage_redirect use when signing blob IDs
  # (activestorage/config/routes.rb). Applied from config.to_prepare onto
  # ActiveStorage.singleton_class so Settings take effect without copying
  # route helpers. Re-check on Rails upgrades.
  module ActiveStorageUrlsExpireIn
    def urls_expire_in
      Pwpush::FileLimits.blob_url_expires_in
    end
  end
end
