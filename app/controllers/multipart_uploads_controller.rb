# frozen_string_literal: true

# Browser-driven S3 multipart uploads for file pushes.
# Create / sign / complete / abort require the same login as creating a file
# push. These endpoints exist only for S3-compatible Active Storage.
class MultipartUploadsController < ApplicationController
  before_action :require_file_push_creator
  before_action :require_multipart_available

  def create
    session = Pwpush::Multipart::Session.create!(
      user: current_user,
      filename: params[:filename],
      byte_size: params[:byte_size],
      content_type: params[:content_type]
    )
    render json: session.as_json, status: :created
  rescue Pwpush::Multipart::Session::Error => error
    render json: {error: error.message}, status: error.status
  end

  def parts
    render json: current_session.sign_parts(params[:part_numbers])
  rescue Pwpush::Multipart::Session::Error => error
    render json: {error: error.message}, status: error.status
  end

  def complete
    render json: current_session.complete!(params[:parts])
  rescue Pwpush::Multipart::Session::Error => error
    render json: {error: error.message}, status: error.status
  end

  def abort
    current_session.abort!
    head :no_content
  rescue Pwpush::Multipart::Session::Error => error
    render json: {error: error.message}, status: error.status
  end

  private

  def current_session
    Pwpush::Multipart::Session.find!(params[:signed_id], user: current_user)
  end

  def require_file_push_creator
    if Settings.disable_logins || !Settings.enable_file_pushes
      render json: {error: I18n._("File pushes are disabled.")}, status: :not_found
      return
    end

    authenticate_user!
  end

  def require_multipart_available
    return if Pwpush::Multipart.available?

    render json: {error: I18n._("Multipart uploads are not available.")}, status: :not_found
  end
end
