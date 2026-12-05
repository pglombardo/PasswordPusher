# frozen_string_literal: true

module Pwpush
  # Shared rules for creating file-push uploads (direct uploads and S3 multipart).
  # Matches PushesController#check_allowed for kind "file" and the multipart
  # upload endpoints. Settings.allow_anonymous applies to text, URL, and QR
  # pushes only — file-push creation always requires a signed-in user.
  module FilePushPolicy
    module_function

    def available?
      Settings.enable_file_pushes && !Settings.disable_logins && !ENV.key?("PWP_PUBLIC_GATEWAY")
    end

    def creation_requires_login?
      true
    end
  end
end
