# frozen_string_literal: true

module Pwpush
  module Multipart
    # Creates, signs, completes, and aborts one S3 multipart upload bound to
    # an unattached Active Storage blob and the user who started it.
    class Session
      class Error < StandardError
        attr_reader :status

        def initialize(message, status: :unprocessable_content)
          super(message)
          @status = status
        end
      end

      attr_reader :blob, :user

      def self.create!(user:, filename:, byte_size:, content_type:)
        ensure_available!

        begin
          byte_size = Integer(byte_size)
        rescue ArgumentError, TypeError
          raise Error, I18n._("File size is invalid.")
        end
        raise Error, I18n._("File size is invalid.") unless byte_size.positive?
        unless FileLimits.allowed_byte_size?(byte_size)
          raise Error, FileLimits.too_large_message(filename: filename)
        end

        sanitized = ActiveStorage::Filename.new(filename.to_s).sanitized
        raise Error, I18n._("A filename is required.") if sanitized.blank?

        type = content_type.to_s.strip
        type = "application/octet-stream" if type.blank?

        part_size = Multipart.part_size_for(byte_size)
        blob = ActiveStorage::Blob.new(
          filename: sanitized,
          byte_size: byte_size,
          content_type: type,
          checksum: nil
        )
        blob.metadata = {
          USER_METADATA_KEY => user.id.to_s,
          PART_SIZE_METADATA_KEY => part_size.to_s
        }
        blob.composed = true
        blob.identified = true
        blob.analyzed = true
        blob.save!

        upload_id = Multipart.backend.create_upload(
          key: blob.key,
          content_type: blob.content_type,
          content_disposition: content_disposition_for(blob)
        )
        blob.update!(metadata: blob.metadata.merge(UPLOAD_ID_METADATA_KEY => upload_id))

        new(blob: blob.reload, user: user)
      rescue Error
        blob&.destroy
        raise
      rescue => error
        raise error unless aws_s3_error?(error)

        blob&.destroy
        Rails.logger.error("Multipart upload create failed: #{error.class}: #{error.message}")
        raise Error, I18n._("Could not start the upload. Please try again."), status: :bad_gateway
      end

      def self.find!(signed_id, user:)
        ensure_available!

        blob = ActiveStorage::Blob.find_signed(signed_id, purpose: :blob_id)
        raise Error.new(I18n._("Upload not found."), status: :not_found) unless blob

        new(blob: blob, user: user).tap(&:assert_owner!)
      rescue ActiveSupport::MessageVerifier::InvalidSignature, ActiveRecord::RecordNotFound
        raise Error.new(I18n._("Upload not found."), status: :not_found)
      end

      def self.ensure_available!
        raise Error.new(I18n._("Multipart uploads are not available."), status: :not_found) unless Multipart.available?
      end

      def self.content_disposition_for(blob)
        ActionDispatch::Http::ContentDisposition.format(
          disposition: "inline",
          filename: blob.filename.to_s
        )
      end

      def self.aws_s3_error?(error)
        error.class.name.start_with?("Aws::S3::Errors::")
      end

      def self.aws_s3_missing_upload?(error)
        ["Aws::S3::Errors::NoSuchUpload", "Aws::S3::Errors::NotFound"].include?(error.class.name)
      end

      def initialize(blob:, user:)
        @blob = blob
        @user = user
      end

      def assert_owner!
        raise Error.new(I18n._("Upload not found."), status: :not_found) unless owner?
        raise Error.new(I18n._("This upload has already been attached."), status: :conflict) if blob.attachments.exists?
        raise Error.new(I18n._("Upload not found."), status: :not_found) if upload_id.blank?
      end

      def owner?
        blob.metadata[USER_METADATA_KEY].to_s == user.id.to_s
      end

      def upload_id
        blob.metadata[UPLOAD_ID_METADATA_KEY]
      end

      def part_size
        stored = blob.metadata[PART_SIZE_METADATA_KEY].to_i
        stored.positive? ? stored : Multipart.part_size_for(blob.byte_size)
      end

      def expected_part_count
        Multipart.part_count_for(blob.byte_size, part_size)
      end

      def as_json
        {
          signed_id: blob.signed_id,
          upload_id: upload_id,
          key: blob.key,
          filename: blob.filename.to_s,
          byte_size: blob.byte_size,
          content_type: blob.content_type,
          part_size: part_size,
          part_count: expected_part_count
        }
      end

      def sign_parts(part_numbers)
        numbers = Array(part_numbers).map { |number| Integer(number) }
        raise Error, I18n._("No parts were requested.") if numbers.empty?
        raise Error, I18n._("Too many parts requested at once.") if numbers.size > MAX_SIGNED_PARTS

        numbers.each { |number| assert_part_number!(number) }

        expires_in = FileLimits.direct_upload_url_expires_in
        {
          parts: numbers.map { |number|
            {
              part_number: number,
              url: Multipart.backend.presign_part(
                key: blob.key,
                upload_id: upload_id,
                part_number: number,
                expires_in: expires_in
              )
            }
          },
          expires_in: expires_in.to_i
        }
      rescue ArgumentError, TypeError
        raise Error, I18n._("Part numbers are invalid.")
      end

      def complete!(parts)
        normalized = normalize_parts(parts)
        assert_complete_parts!(normalized)

        unless Multipart.backend.object_exists?(blob.key)
          Multipart.backend.complete_upload(
            key: blob.key,
            upload_id: upload_id,
            parts: normalized
          )
        end

        record_completed_object!
        as_json.merge(completed: true)
      rescue Error
        raise
      rescue => error
        raise error unless self.class.aws_s3_error?(error)

        Rails.logger.error("Multipart upload complete failed: #{error.class}: #{error.message}")
        raise Error, I18n._("Could not complete the upload. Please try again."), status: :bad_gateway
      end

      def abort!
        Multipart.backend.abort_upload(key: blob.key, upload_id: upload_id)
      rescue => error
        raise error unless self.class.aws_s3_missing_upload?(error)
      ensure
        blob.purge
      end

      private

      def assert_part_number!(number)
        unless number.between?(1, expected_part_count)
          raise Error, I18n._("Part number is out of range.")
        end
      end

      def normalize_parts(parts)
        Array(parts).map { |part|
          hash = part.respond_to?(:to_unsafe_h) ? part.to_unsafe_h : part.to_h
          {
            part_number: Integer(hash[:part_number] || hash["part_number"]),
            etag: (hash[:etag] || hash["etag"]).to_s.strip
          }
        }.sort_by { |part| part[:part_number] }
      rescue ArgumentError, TypeError
        raise Error, I18n._("Uploaded parts are invalid.")
      end

      def record_completed_object!
        info = Multipart.backend.head_object(blob.key)
        actual_size = parse_content_length(info)

        unless actual_size == blob.byte_size
          discard_stored_object!
          raise Error, I18n._("The uploaded file does not match the expected size.")
        end

        unless FileLimits.allowed_byte_size?(actual_size)
          discard_stored_object!
          raise Error, FileLimits.too_large_message(filename: blob.filename.to_s)
        end

        attrs = {
          byte_size: actual_size,
          metadata: blob.metadata.merge(COMPLETED_METADATA_KEY => true)
        }
        checksum = info.is_a?(Hash) ? info[:checksum].presence : nil
        attrs[:checksum] = checksum if checksum
        blob.update!(attrs)
      end

      def parse_content_length(info)
        Integer(info.fetch(:content_length))
      rescue ArgumentError, TypeError, KeyError, NoMethodError
        nil
      end

      def discard_stored_object!
        begin
          Multipart.backend.delete_object(blob.key)
        rescue => error
          raise error unless self.class.aws_s3_error?(error)
        end
        begin
          Multipart.backend.abort_upload(key: blob.key, upload_id: upload_id)
        rescue => error
          raise error unless self.class.aws_s3_error?(error) || self.class.aws_s3_missing_upload?(error)
        end
      ensure
        blob.purge if blob.persisted?
      end

      def assert_complete_parts!(parts)
        raise Error, I18n._("Uploaded parts are incomplete.") if parts.size != expected_part_count

        parts.each_with_index do |part, index|
          raise Error, I18n._("Uploaded parts are incomplete.") if part[:part_number] != index + 1
          raise Error, I18n._("Uploaded parts are incomplete.") if part[:etag].blank?
        end
      end
    end
  end
end
