# frozen_string_literal: true

# File-push size limits and signed URL lifetimes are configured in
# Settings.files (PWP__FILES__*). Blob methods read those values per call.
#
# These prepends/includes target the live Active Storage engine constants
# (activestorage 8.1.4.1). The engine uses isolate_namespace and is in
# config.eager_load_namespaces, so a same-named controller under
# app/controllers/active_storage/ is not guaranteed to replace the gem class
# when config.eager_load = true. config.to_prepare runs after eager load and
# patches the constant that actually serves requests. Do not replace this with
# an app override of DirectUploadsController. Re-check on Rails upgrades.
Rails.application.config.to_prepare do
  ActiveStorage::Blob.prepend(Pwpush::ActiveStorageUrlExpiry)
  ActiveStorage::DirectUploadsController.prepend(Pwpush::DirectUploadSizeLimit)
  Pwpush::DirectUploadsProtection.install!
  ActiveStorage.singleton_class.prepend(Pwpush::ActiveStorageUrlsExpireIn)
end

# azure-blob 0.10+ already signs SAS URLs as sv=2024-05-04 (Put Blob up to
# 5000 MiB). Fail boot on Microsoft storage if a downgrade reintroduces #1208.
# Also fail boot on a max_file_size typo so it cannot silently disable the cap.
Rails.application.config.after_initialize do
  Pwpush::FileLimits.max_file_size_bytes
  Pwpush::Multipart.part_size_bytes
  Pwpush::Multipart.concurrency

  next unless Settings.files&.storage.to_s == "microsoft"

  require "azure_blob"
  Pwpush::AzureSas.assert_sufficient!
end
