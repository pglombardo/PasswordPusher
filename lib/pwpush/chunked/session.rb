# frozen_string_literal: true

require "openssl"

module Pwpush
  module Chunked
    # Creates, appends, completes, and aborts one local-disk chunked upload
    # bound to an unattached Active Storage blob and the user who started it.
    #
    # Chunks are written directly to DiskService#path_for (activestorage 8.1.4.1,
    # activestorage/lib/active_storage/service/disk_service.rb) so finalize is a
    # metadata update, not a copy. Re-check on Rails upgrades if DiskService
    # changes its on-disk layout or path_for security checks.
    #
    # Offset tracking, flock, and id/path confinement follow the TusUploadStore
    # approach from #4188 (Lukas Malyszko) without the TUS protocol or a
    # tmp/uploads staging copy.
    class Session
      class Error < StandardError
        attr_reader :status

        def initialize(message, status: :unprocessable_content)
          super(message)
          @status = status
        end
      end

      class OffsetMismatch < Error
        attr_reader :current_offset

        def initialize(current_offset)
          @current_offset = current_offset
          super(I18n._("Upload offset does not match."), status: :conflict)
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

        assert_under_incomplete_cap!(user)

        blob = ActiveStorage::Blob.new(
          filename: sanitized,
          byte_size: byte_size,
          content_type: type,
          checksum: nil
        )
        blob.metadata = {
          USER_METADATA_KEY => user.id.to_s,
          CHUNK_SIZE_METADATA_KEY => Chunked.chunk_size_bytes.to_s
        }
        blob.composed = true
        blob.identified = true
        blob.analyzed = true
        blob.save!

        new(blob: blob, user: user)
      rescue Error
        blob&.destroy
        raise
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
        raise Error.new(I18n._("Chunked uploads are not available."), status: :not_found) unless Chunked.available?
      end

      def self.assert_under_incomplete_cap!(user)
        cap = Settings.files&.max_file_uploads.to_i
        cap = 10 unless cap.positive?
        return if incomplete_count_for(user) < cap

        raise Error.new(
          I18n._("Too many incomplete uploads. Cancel one or wait for cleanup."),
          status: :conflict
        )
      end

      def self.incomplete_count_for(user)
        count = 0
        ActiveStorage::Blob.unattached.where("active_storage_blobs.created_at > ?", INCOMPLETE_RETENTION.ago).find_each do |blob|
          next unless Chunked.chunked_blob?(blob)
          next if Chunked.completed?(blob)
          next unless blob.metadata[USER_METADATA_KEY].to_s == user.id.to_s

          count += 1
        end
        count
      end

      def self.cleanup_stale!(older_than: INCOMPLETE_RETENTION)
        cutoff = older_than.ago
        count = 0
        ActiveStorage::Blob.unattached.where("active_storage_blobs.created_at < ?", cutoff).find_each do |blob|
          next unless Chunked.chunked_blob?(blob)
          next if Chunked.completed?(blob)
          next unless stale_incomplete?(blob, cutoff)

          purge_incomplete!(blob)
          count += 1
        end
        count
      end

      def self.stale_incomplete?(blob, cutoff)
        path = disk_blob_path(blob)
        if path && File.exist?(path)
          File.mtime(path) < cutoff
        else
          blob.created_at < cutoff
        end
      end

      def self.disk_blob_path(blob)
        service = ActiveStorage::Blob.service
        return unless service.class.name == "ActiveStorage::Service::DiskService" # rubocop:disable Style/ClassEqualityComparison

        service.path_for(blob.key)
      end

      def self.purge_incomplete!(blob)
        path = disk_blob_path(blob)
        FileUtils.rm_f("#{path}.lock") if path
        blob.purge
      end

      def initialize(blob:, user:)
        @blob = blob
        @user = user
      end

      def assert_owner!
        raise Error.new(I18n._("Upload not found."), status: :not_found) unless owner?
        raise Error.new(I18n._("This upload has already been attached."), status: :conflict) if blob.attachments.exists?
      end

      def owner?
        blob.metadata[USER_METADATA_KEY].to_s == user.id.to_s
      end

      def chunk_size
        stored = blob.metadata[CHUNK_SIZE_METADATA_KEY].to_i
        stored.positive? ? stored : Chunked.chunk_size_bytes
      end

      def current_offset
        path = blob_path
        File.exist?(path) ? File.size(path) : 0
      end

      def as_json
        {
          signed_id: blob.signed_id,
          filename: blob.filename.to_s,
          byte_size: blob.byte_size,
          content_type: blob.content_type,
          chunk_size: chunk_size,
          offset: current_offset,
          completed: Chunked.completed?(blob)
        }
      end

      def append!(offset:, io:, max_bytes: nil)
        raise Error, I18n._("This upload is already complete.") if Chunked.completed?(blob)

        begin
          offset = Integer(offset)
        rescue ArgumentError, TypeError
          raise Error, I18n._("Upload offset is invalid.")
        end
        raise Error, I18n._("Upload offset is invalid.") if offset.negative?

        limit = max_bytes.present? ? Integer(max_bytes) : chunk_size
        raise Error, I18n._("Chunk is too large.") unless limit.positive?
        raise Error.new(I18n._("Chunk is too large."), status: :content_too_large) if limit > chunk_size

        with_lock do
          current = current_offset
          raise OffsetMismatch, current if offset != current

          remaining = blob.byte_size - current
          if remaining <= 0
            return as_json.merge(offset: current)
          end

          copy_limit = [remaining, limit].min
          written = write_chunk(io, copy_limit)
          as_json.merge(offset: current + written)
        end
      end

      def complete!
        with_lock do
          if Chunked.completed?(blob) && current_offset == blob.byte_size
            return as_json.merge(completed: true)
          end

          actual = current_offset
          unless actual == blob.byte_size
            raise Error, I18n._("The uploaded file does not match the expected size.")
          end

          unless FileLimits.allowed_byte_size?(actual)
            abort_locked!
            raise Error, FileLimits.too_large_message(filename: blob.filename.to_s)
          end

          attrs = {
            byte_size: actual,
            metadata: blob.metadata.merge(COMPLETED_METADATA_KEY => true)
          }
          checksum = checksum_for_complete
          attrs[:checksum] = checksum if checksum
          blob.update!(attrs)
          delete_lock_file
          as_json.merge(completed: true, offset: actual)
        end
      end

      def abort!
        with_lock do
          abort_locked!
        end
      end

      private

      def disk_service
        service = ActiveStorage::Blob.service
        unless service.class.name == "ActiveStorage::Service::DiskService" # rubocop:disable Style/ClassEqualityComparison
          raise Error.new(I18n._("Chunked uploads are not available."), status: :not_found)
        end

        service
      end

      def blob_path
        disk_service.path_for(blob.key)
      end

      def lock_path
        "#{blob_path}.lock"
      end

      def with_lock
        path = blob_path
        FileUtils.mkdir_p(File.dirname(path))
        File.open(lock_path, File::CREAT | File::RDWR) do |lock|
          lock.flock(File::LOCK_EX)
          yield
        end
      end

      def write_chunk(io, limit)
        begin
          io.rewind if io.respond_to?(:rewind)
        rescue IOError, Errno::ESPIPE
          nil
        end
        mode = File.exist?(blob_path) ? "ab" : "wb"
        File.open(blob_path, mode) do |file|
          copy_stream(io, file, limit)
        end
      end

      # Stream at most +limit+ bytes. Never loads the whole request or file
      # into a Ruby string.
      def copy_stream(src, dest, limit)
        copied = 0
        while copied < limit
          data = src.read([limit - copied, COPY_BUFFER_SIZE].min)
          break if data.nil? || data.empty?

          dest.write(data)
          copied += data.bytesize
        end
        copied
      end

      def checksum_for_complete
        path = blob_path
        return unless File.exist?(path)
        return if File.size(path) > CHECKSUM_MAX_BYTES

        OpenSSL::Digest::MD5.file(path).base64digest
      end

      def abort_locked!
        path = blob_path
        FileUtils.rm_f(path)
        delete_lock_file
        blob.purge if blob.persisted?
      end

      def delete_lock_file
        FileUtils.rm_f(lock_path)
      rescue Errno::ENOENT
        nil
      end
    end
  end
end
