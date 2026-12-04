# frozen_string_literal: true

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
    end
  end
end
