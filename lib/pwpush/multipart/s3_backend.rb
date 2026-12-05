# frozen_string_literal: true

require "base64"

module Pwpush
  module Multipart
    # Thin wrapper around the Active Storage S3 client for multipart APIs.
    class S3Backend
      def initialize
        require "aws-sdk-s3"
      end

      def create_upload(key:, content_type:, content_disposition:)
        response = client.create_multipart_upload(
          bucket: bucket_name,
          key: key,
          content_type: content_type,
          content_disposition: content_disposition
        )
        response.upload_id
      end

      def presign_part(key:, upload_id:, part_number:, expires_in:)
        presigner.presigned_url(
          :upload_part,
          bucket: bucket_name,
          key: key,
          upload_id: upload_id,
          part_number: part_number,
          expires_in: expires_in.to_i
        )
      end

      def complete_upload(key:, upload_id:, parts:)
        client.complete_multipart_upload(
          bucket: bucket_name,
          key: key,
          upload_id: upload_id,
          multipart_upload: {
            parts: parts.map { |part|
              {
                etag: quoted_etag(part.fetch(:etag)),
                part_number: part.fetch(:part_number)
              }
            }
          }
        )
      end

      def abort_upload(key:, upload_id:)
        client.abort_multipart_upload(
          bucket: bucket_name,
          key: key,
          upload_id: upload_id
        )
      end

      def object_exists?(key)
        service.exist?(key)
      end

      def head_object(key)
        response = client.head_object(bucket: bucket_name, key: key)
        {
          content_length: response.content_length,
          checksum: checksum_from_head(response)
        }
      end

      def delete_object(key)
        service.delete(key)
      end

      private

      def service
        ActiveStorage::Blob.service
      end

      def client
        service.client.client
      end

      def bucket_name
        service.bucket.name
      end

      def presigner
        @presigner ||= Aws::S3::Presigner.new(client: client)
      end

      def quoted_etag(etag)
        value = etag.to_s.delete_prefix('"').delete_suffix('"')
        %("#{value}")
      end

      def checksum_from_head(response)
        sha = response.respond_to?(:checksum_sha256) ? response.checksum_sha256 : nil
        return sha if sha.present?

        etag = response.etag.to_s.delete_prefix('"').delete_suffix('"')
        return if etag.blank? || etag.include?("-")
        return unless etag.match?(/\A[0-9a-fA-F]{32}\z/)

        Base64.strict_encode64([etag].pack("H*"))
      end
    end
  end
end
