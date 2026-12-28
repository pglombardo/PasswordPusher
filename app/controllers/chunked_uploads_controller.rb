# frozen_string_literal: true

# Browser-driven local-disk chunked uploads for file pushes.
# Create / append / complete / abort require the same login as creating a file
# push. These endpoints exist only for Disk Active Storage.
class ChunkedUploadsController < ApplicationController
  include Pwpush::FilePushAuthorization

  before_action :require_file_push_creator
  before_action :require_chunked_available

  rate_limit to: 30, within: 1.minute, only: :create,
    by: -> { current_user&.id },
    name: "chunked-create",
    with: -> { render json: {error: I18n._("Too many requests. Please try again in a minute.")}, status: :too_many_requests }

  rate_limit to: Pwpush::Chunked::CHUNK_PUTS_PER_MINUTE, within: 1.minute, only: :chunks,
    by: -> { current_user&.id },
    name: "chunked-chunks",
    with: -> { render json: {error: I18n._("Too many requests. Please try again in a minute.")}, status: :too_many_requests }

  def create
    session = Pwpush::Chunked::Session.create!(
      user: current_user,
      filename: params[:filename],
      byte_size: params[:byte_size],
      content_type: params[:content_type]
    )
    render json: session.as_json, status: :created
  rescue Pwpush::Chunked::Session::Error => error
    render json: {error: error.message}, status: error.status
  end

  def show
    render json: current_session.as_json
  rescue Pwpush::Chunked::Session::Error => error
    render json: {error: error.message}, status: error.status
  end

  def chunks
    session = current_session
    if request.content_length.present? && request.content_length > session.chunk_size
      render json: {error: I18n._("Chunk is too large.")}, status: :content_too_large
      return
    end

    result = session.append!(
      offset: upload_offset,
      io: request.body,
      max_bytes: session.chunk_size
    )
    render json: result
  rescue Pwpush::Chunked::Session::OffsetMismatch => error
    render json: {error: error.message, offset: error.current_offset}, status: error.status
  rescue Pwpush::Chunked::Session::Error => error
    render json: {error: error.message}, status: error.status
  end

  def complete
    render json: current_session.complete!.merge(completed: true)
  rescue Pwpush::Chunked::Session::Error => error
    render json: {error: error.message}, status: error.status
  end

  def abort
    current_session.abort!
    head :no_content
  rescue Pwpush::Chunked::Session::Error => error
    render json: {error: error.message}, status: error.status
  end

  private

  def current_session
    Pwpush::Chunked::Session.find!(signed_id_param, user: current_user)
  end

  def signed_id_param
    header = request.headers["X-Pwp-Signed-Id"].presence
    return header if header
    return if request.get? || request.head?

    params[:signed_id].presence
  end

  def upload_offset
    params[:offset].presence || request.headers["Upload-Offset"]
  end

  def require_chunked_available
    return if Pwpush::Chunked.available?

    render json: {error: I18n._("Chunked uploads are not available.")}, status: :not_found
  end
end
