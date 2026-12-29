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

        assert_under_incomplete_cap!(user)

        blob = ActiveStorage::Blob.new(
          filename: sanitized,
          byte_size: byte_size,
          content_type: sanitize_content_type(content_type),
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

        blob = ActiveStorage::Blob.find_signed(signed_id, purpose: SIGNED_ID_PURPOSE)
        raise Error.new(I18n._("Upload not found."), status: :not_found) unless blob

        new(blob: blob, user: user).tap(&:assert_owner!)
      rescue ActiveSupport::MessageVerifier::InvalidSignature, ActiveRecord::RecordNotFound
        raise Error.new(I18n._("Upload not found."), status: :not_found)
      end

      def self.ensure_available!
        raise Error.new(I18n._("Chunked uploads are not available."), status: :not_found) unless Chunked.available?
      end

      def self.sanitize_content_type(type)
        value = type.to_s.strip
        return "application/octet-stream" if value.blank? || value.bytesize > 255
        return "application/octet-stream" unless value.match?(CONTENT_TYPE_PATTERN)

        value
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
        ActiveStorage::Blob.unattached.find_each do |blob|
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

          count += 1 if try_purge_incomplete!(blob, cutoff)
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
        return unless blob.service_name == service.name.to_s

        path = service.path_for(blob.key)
        return unless confined_to_service_root?(path, service)

        path
      end

      def self.confined_to_service_root?(path, service)
        root = "#{File.expand_path(service.root)}#{File::SEPARATOR}"
        File.expand_path(path).start_with?(root)
      end

      def self.lock_inode_matches?(lock, path)
        File.stat(path).ino == lock.stat.ino
      rescue Errno::ENOENT
        false
      end

      def self.try_purge_incomplete!(blob, cutoff)
        path = disk_blob_path(blob)
        lock_path = path && "#{path}.lock"
        purged = false

        if lock_path
          FileUtils.mkdir_p(File.dirname(path))
          File.open(lock_path, File::CREAT | File::RDWR) do |lock|
            return false unless lock.flock(File::LOCK_EX | File::LOCK_NB)
            return false unless lock_inode_matches?(lock, lock_path)

            purged = purge_if_eligible!(blob, cutoff)
          end
          FileUtils.rm_f(lock_path) if purged
        else
          purged = purge_if_eligible!(blob, cutoff)
        end

        purged
      rescue => error
        Rails.logger.warn("Chunked upload cleanup skipped blob=#{blob.id} (#{error.class})")
        false
      end

      def self.purge_if_eligible!(blob, cutoff)
        blob.reload
        return false if Chunked.completed?(blob)
        return false unless stale_incomplete?(blob, cutoff)
        return false if blob.attachments.exists?

        blob.purge
        true
      rescue ActiveRecord::RecordNotFound
        false
      end

      def self.purge_incomplete!(blob)
        try_purge_incomplete!(blob, Time.current)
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
        return false unless user&.id.present? && blob.metadata[USER_METADATA_KEY].present?

        blob.metadata[USER_METADATA_KEY].to_s == user.id.to_s
      end

      def chunk_size
        stored = blob.metadata[CHUNK_SIZE_METADATA_KEY].to_i
        return Chunked.chunk_size_bytes unless stored.positive?

        [stored, Chunked.chunk_size_bytes].min
      end

      def current_offset
        path = blob_path
        File.exist?(path) ? File.size(path) : 0
      end

      def upload_signed_id
        blob.signed_id(purpose: SIGNED_ID_PURPOSE, expires_in: INCOMPLETE_RETENTION)
      end

      def as_json(signed_id: nil)
        {
          signed_id: signed_id || upload_signed_id,
          filename: blob.filename.to_s,
          byte_size: blob.byte_size,
          content_type: blob.content_type,
          chunk_size: chunk_size,
          offset: current_offset,
          completed: Chunked.completed?(blob)
        }
      end

      def append!(offset:, io:, max_bytes: nil)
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
          refresh_blob!
          raise Error, I18n._("This upload is already complete.") if Chunked.completed?(blob)
          raise Error.new(I18n._("This upload has already been attached."), status: :conflict) if blob.attachments.exists?

          current = current_offset
          raise OffsetMismatch, current if offset != current

          remaining = blob.byte_size - current
          if remaining <= 0
            return as_json.merge(offset: current)
          end

          copy_limit = [remaining, limit].min
          written = write_chunk(io, copy_limit)
          if remaining.positive? && written.zero?
            raise Error, I18n._("Chunk is empty.")
          end
          overflow = io.read(1)
          if overflow.present?
            rollback_partial_write!(current)
            raise Error.new(I18n._("Chunk is too large."), status: :content_too_large)
          end

          as_json.merge(offset: current + written)
        end
      end

      def complete!
        result = with_lock do
          refresh_blob!
          raise Error.new(I18n._("This upload has already been attached."), status: :conflict) if blob.attachments.exists?

          if Chunked.completed?(blob) && current_offset == blob.byte_size
            as_json(signed_id: blob.signed_id).merge(completed: true)
          else
            finalize_locked!
          end
        end
        delete_lock_file
        result
      end

      def abort!
        with_lock do
          refresh_blob!
          abort_locked!
        end
        delete_lock_file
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
        service = disk_service
        unless blob.service_name == service.name.to_s
          raise Error.new(I18n._("Upload not found."), status: :not_found)
        end

        path = service.path_for(blob.key)
        unless self.class.confined_to_service_root?(path, service)
          raise Error.new(I18n._("Upload not found."), status: :not_found)
        end

        path
      end

      def lock_path
        "#{blob_path}.lock"
      end

      def with_lock
        FileUtils.mkdir_p(File.dirname(blob_path))
        8.times do
          File.open(lock_path, File::CREAT | File::RDWR) do |lock|
            lock.flock(File::LOCK_EX)
            return yield if self.class.lock_inode_matches?(lock, lock_path)
          end
        end
        raise Error.new(I18n._("Could not acquire upload lock."), status: :conflict)
      end

      def refresh_blob!
        blob.reload
      rescue ActiveRecord::RecordNotFound
        raise Error.new(I18n._("Upload not found."), status: :not_found)
      end

      def write_chunk(io, limit)
        begin
          io.rewind if io.respond_to?(:rewind)
        rescue IOError, Errno::ESPIPE
          nil
        end
        copy_stream(io, limit)
      end

      # Stream at most +limit+ bytes. Never loads the whole request or file
      # into a Ruby string. The blob file is not created until the first
      # non-empty buffer is read.
      def copy_stream(src, limit)
        copied = 0
        file = nil
        begin
          while copied < limit
            data = src.read([limit - copied, COPY_BUFFER_SIZE].min)
            break if data.nil? || data.empty?

            file ||= File.open(blob_path, File.exist?(blob_path) ? "ab" : "wb")
            file.write(data)
            copied += data.bytesize
          end
        ensure
          file&.close
        end
        copied
      end

      def rollback_partial_write!(previous_size)
        path = blob_path
        return unless File.exist?(path)

        if previous_size.zero?
          FileUtils.rm_f(path)
        else
          File.truncate(path, previous_size)
        end
      end

      def checksum_for_complete
        path = blob_path
        return unless File.exist?(path)
        return if File.size(path) > CHECKSUM_MAX_BYTES

        OpenSSL::Digest::MD5.file(path).base64digest
      end

      def detect_content_type
        path = blob_path
        return unless File.exist?(path)

        Marcel::MimeType.for(
          Pathname.new(path),
          name: blob.filename.to_s,
          declared_type: blob.content_type
        )
      end

      def finalize_locked!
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
        detected = detect_content_type
        attrs[:content_type] = detected if detected.present?
        blob.update!(attrs)
        as_json(signed_id: blob.signed_id).merge(completed: true, offset: actual)
      end

      def abort_locked!
        if blob.attachments.exists?
          raise Error.new(I18n._("This upload has already been attached."), status: :conflict)
        end

        FileUtils.rm_f(blob_path)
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
