# frozen_string_literal: true

# App override of Active Storage's DirectUploadsController so blob creation
# uses the same file-push authorization as multipart uploads and
# PushesController#check_allowed. Retrieval routes (blobs/redirect, proxy,
# representations) are unchanged so push recipients can still download files.
class ActiveStorage::DirectUploadsController < ActiveStorage::BaseController
  include Devise::Controllers::Helpers
  include Pwpush::FilePushAuthorization

  before_action :require_file_push_creator

  rate_limit to: 30, within: 1.minute, only: :create,
    by: -> { current_user&.id || request.remote_ip },
    name: "direct-uploads-create",
    with: -> { render json: {error: I18n._("Too many requests. Please try again in a minute.")}, status: :too_many_requests }

  def create
    blob = ActiveStorage::Blob.create_before_direct_upload!(**blob_args)
    render json: direct_upload_json(blob)
  end

  private

  def blob_args
    params.expect(blob: [:filename, :byte_size, :checksum, :content_type, metadata: {}]).to_h.symbolize_keys
  end

  def direct_upload_json(blob)
    blob.as_json(root: false, methods: :signed_id).merge(direct_upload: {
      url: blob.service_url_for_direct_upload,
      headers: blob.service_headers_for_direct_upload
    })
  end
end
