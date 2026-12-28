# frozen_string_literal: true

module Pwpush
  # File-push creation rules for ActiveStorage::DirectUploadsController#create
  # (activestorage/app/controllers/active_storage/direct_uploads_controller.rb,
  # activestorage 8.1.4.1).
  #
  # Installed onto the engine constant from config.to_prepare (see
  # config/initializers/active_storage_file_limits.rb) so the callbacks apply
  # to the class that serves POST /pfb/direct_uploads after eager load. A
  # same-named controller in app/controllers/ is not used: the engine is
  # isolate_namespace and eager-loaded, so that override may not win. This
  # module does not copy #create / #blob_args / #direct_upload_json; it adds
  # before_action and rate_limit around the gem action. Include is skipped
  # when already present so reloads do not stack duplicate callbacks.
  # Re-check on Rails upgrades.
  module DirectUploadsProtection
    extend ActiveSupport::Concern

    included do
      include Devise::Controllers::Helpers
      include Pwpush::FilePushAuthorization

      before_action :require_file_push_creator
      before_action :reject_reserved_blob_metadata, only: :create

      rate_limit to: 30, within: 1.minute, only: :create,
        by: -> { current_user&.id || session.id&.to_s.presence || "anon" },
        name: "direct-uploads-create",
        with: -> { render json: {error: I18n._("Too many requests. Please try again in a minute.")}, status: :too_many_requests }
    end

    def self.install!
      controller = ActiveStorage::DirectUploadsController
      controller.include(self) unless controller.include?(self)
    end

    private

    def reject_reserved_blob_metadata
      metadata = params.dig(:blob, :metadata)
      return if metadata.blank?
      return unless metadata.respond_to?(:keys)

      reserved = metadata.keys.any? { |key| key.to_s.start_with?("chunked_", "multipart_") }
      return unless reserved

      render json: {error: I18n._("Invalid blob metadata.")}, status: :unprocessable_content
    end
  end
end
