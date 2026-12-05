# frozen_string_literal: true

module Pwpush
  # JSON authorization for file-push blob creation endpoints.
  module FilePushAuthorization
    extend ActiveSupport::Concern

    private

    def require_file_push_creator
      unless Pwpush::FilePushPolicy.available?
        render json: {error: I18n._("File pushes are disabled.")}, status: :not_found
        return
      end

      authenticate_user! if Pwpush::FilePushPolicy.creation_requires_login?
    end
  end
end
