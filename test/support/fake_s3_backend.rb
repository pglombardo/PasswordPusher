# frozen_string_literal: true

class FakeS3Backend
  attr_reader :uploads, :completed, :aborted, :signed_parts, :deleted
  attr_accessor :next_content_length, :next_checksum

  def initialize
    @uploads = {}
    @completed = []
    @aborted = []
    @signed_parts = []
    @deleted = []
    @objects = {}
  end

  def create_upload(key:, content_type:, content_disposition:)
    id = "upload-#{SecureRandom.hex(8)}"
    @uploads[id] = {
      key: key,
      content_type: content_type,
      content_disposition: content_disposition,
      parts: {}
    }
    id
  end

  def presign_part(key:, upload_id:, part_number:, expires_in:)
    @signed_parts << {key: key, upload_id: upload_id, part_number: part_number, expires_in: expires_in}
    "https://s3.test/#{key}?partNumber=#{part_number}&uploadId=#{upload_id}"
  end

  def complete_upload(key:, upload_id:, parts:)
    @completed << {key: key, upload_id: upload_id, parts: parts}
    @objects[key] = {
      content_length: next_content_length,
      checksum: next_checksum
    }
  end

  def abort_upload(key:, upload_id:)
    @aborted << {key: key, upload_id: upload_id}
    @objects.delete(key)
  end

  def object_exists?(key)
    @objects.key?(key)
  end

  def head_object(key)
    @objects[key]
  end

  def delete_object(key)
    @deleted << key
    @objects.delete(key)
  end
end
