# frozen_string_literal: true

module Pwpush
  # Direct-to-bucket S3 multipart uploads for file pushes.
  #
  # Used only when Active Storage is an S3-compatible service (amazon, minio,
  # Wasabi, R2, Spaces, …). Local disk, GCS, and Azure keep the existing
  # single-PUT Active Storage direct upload path.
  module Multipart
    S3_SERVICE_NAMES = %w[
      amazon
      minio
      backblaze_b2
      cloudflare_r2
      digitalocean_spaces
      linode_object_storage
      wasabi
    ].freeze

    MIN_PART_SIZE = 10.megabytes
    MAX_PARTS = 10_000
    MAX_PART_SIZE = 5.gigabytes
    DEFAULT_PART_SIZE = 16.megabytes
    DEFAULT_CONCURRENCY = 4
    MAX_CONCURRENCY = 16
    MAX_SIGNED_PARTS = 32
    USER_METADATA_KEY = "multipart_user_id"
    UPLOAD_ID_METADATA_KEY = "multipart_upload_id"
    PART_SIZE_METADATA_KEY = "multipart_part_size"

    module_function

    def available?
      return false unless Settings.enable_file_pushes
      return false if Settings.disable_logins

      s3_service?
    end

    def s3_service?
      # Compare the class name so disk/GCS/Azure boots do not load aws-sdk-s3
      # (the S3 service gem is `require: false` until that backend is used).
      ActiveStorage::Blob.service.class.name == "ActiveStorage::Service::S3Service" # rubocop:disable Style/ClassEqualityComparison
    end

    def part_size_bytes
      raw = Settings.files&.multipart_part_size
      parsed = if raw.nil? || raw.to_s.strip.empty?
        DEFAULT_PART_SIZE
      else
        FileLimits.extract_file_size(raw)
      end

      raise ArgumentError, invalid_part_size_message(raw) if parsed.nil? || parsed < MIN_PART_SIZE
      raise ArgumentError, invalid_part_size_message(raw) if parsed > MAX_PART_SIZE

      parsed
    end

    def concurrency
      raw = Settings.files&.multipart_concurrency
      value = if raw.nil? || raw.to_s.strip.empty?
        DEFAULT_CONCURRENCY
      else
        Integer(raw)
      end
      raise ArgumentError, invalid_concurrency_message(raw) unless value.between?(1, MAX_CONCURRENCY)

      value
    rescue ArgumentError, TypeError
      raise ArgumentError, invalid_concurrency_message(raw)
    end

    def part_size_for(byte_size)
      size = part_size_bytes
      return size if byte_size.blank? || byte_size.to_i <= size

      needed = (byte_size.to_f / MAX_PARTS).ceil
      chosen = [size, needed, MIN_PART_SIZE].max
      raise ArgumentError, part_too_large_message(byte_size) if chosen > MAX_PART_SIZE

      chosen
    end

    def part_count_for(byte_size, part_size = part_size_for(byte_size))
      return 0 if byte_size.to_i <= 0

      (byte_size.to_f / part_size).ceil
    end

    def backend
      @backend || S3Backend.new
    end

    def backend=(value)
      @backend = value
    end

    def reset_backend!
      @backend = nil
    end

    def invalid_part_size_message(value)
      "Invalid files.multipart_part_size #{value.inspect}. " \
        "Use a size of at least 10MB (S3 minimum for non-final parts is 5MB; " \
        "10MB keeps 100GB files under the 10,000-part limit with a 16MB default)."
    end

    def invalid_concurrency_message(value)
      "Invalid files.multipart_concurrency #{value.inspect}. Use an integer from 1 to #{MAX_CONCURRENCY}."
    end

    def part_too_large_message(byte_size)
      "File of #{byte_size} bytes cannot be split into at most #{MAX_PARTS} parts of #{MAX_PART_SIZE} bytes."
    end
  end
end
