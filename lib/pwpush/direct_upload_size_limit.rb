# frozen_string_literal: true

module Pwpush
  # Prepends ActiveStorage::DirectUploadsController#create
  # (activestorage/app/controllers/active_storage/direct_uploads_controller.rb,
  # activestorage 8.1.4.1) to reject oversized blobs before the gem creates
  # them. Applied from config.to_prepare onto the live engine constant (the
  # engine is isolate_namespace and eager-loaded, so an app/controllers
  # override may not win). Calls super so the gem #create still runs.
  # Re-check on Rails upgrades.
  module DirectUploadSizeLimit
    def create
      byte_size = params.dig(:blob, :byte_size)
      unless Pwpush::FileLimits.allowed_byte_size?(byte_size)
        render json: {error: Pwpush::FileLimits.too_large_message}, status: :unprocessable_content
        return
      end

      super
    end
  end
end
