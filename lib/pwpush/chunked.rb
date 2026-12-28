# frozen_string_literal: true

module Pwpush
  # Chunked, resumable browser uploads for local-disk Active Storage.
  #
  # Used only when Active Storage is DiskService. S3-compatible storage keeps
  # Pwpush::Multipart (direct-to-bucket). GCS and Azure keep the existing
  # single-PUT Active Storage direct upload.
  #
  # Chunk size is 16MB: small enough for Cloudflare's typical 100MB HTTP body
  # cap and well under common reverse-proxy defaults once operators have raised
  # nginx's 1MB client_max_body_size, large enough that a 100GB file is ~6,400
  # requests instead of ~50,000 (2MB). Thruster's MAX_REQUEST_BODY is already
  # unlimited. No extra setting: reuse PWP__FILES__MAX_FILE_SIZE for the cap.
  module Chunked
    DEFAULT_CHUNK_SIZE = 16.megabytes
    # Whole-file MD5 at complete of a 100GB object can exceed proxy idle
    # timeouts. Size is always verified. Active Storage allows a nil checksum
    # (see db/migrate/20221113194839_remove_not_null_on_active_storage_blobs_checksum).
    CHECKSUM_MAX_BYTES = 2.gigabytes
    INCOMPLETE_RETENTION = 1.day
    USER_METADATA_KEY = "chunked_user_id"
    CHUNK_SIZE_METADATA_KEY = "chunked_chunk_size"
    COMPLETED_METADATA_KEY = "chunked_completed"
    COPY_BUFFER_SIZE = 64.kilobytes
    SIGNED_ID_PURPOSE = :chunked_upload
    CHUNK_PUTS_PER_MINUTE = 300
    CONTENT_TYPE_PATTERN = %r{\A[\w.+-]+/[\w.+-]+\z}

    module_function

    def available?
      return false unless Settings.enable_file_pushes
      return false if Settings.disable_logins

      disk_service?
    end

    def disk_service?
      # Compare the class name so S3/GCS/Azure boots do not assume a disk root.
      ActiveStorage::Blob.service.class.name == "ActiveStorage::Service::DiskService" # rubocop:disable Style/ClassEqualityComparison
    end

    def chunk_size_bytes
      @chunk_size_bytes || DEFAULT_CHUNK_SIZE
    end

    def chunk_size_bytes=(value)
      @chunk_size_bytes = value
    end

    def reset_chunk_size!
      @chunk_size_bytes = nil
    end

    def chunked_blob?(blob)
      return false unless blob

      blob.metadata[USER_METADATA_KEY].present? ||
        blob.metadata[CHUNK_SIZE_METADATA_KEY].present? ||
        blob.metadata.key?(COMPLETED_METADATA_KEY)
    end

    def completed?(blob)
      ActiveModel::Type::Boolean.new.cast(blob.metadata[COMPLETED_METADATA_KEY])
    end
  end
end
