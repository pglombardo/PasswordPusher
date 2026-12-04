# frozen_string_literal: true

# End-to-end multipart verification against a live MinIO bucket.
# Boot with PWP__FILES__STORAGE=minio (see script/multipart_minio_verify.sh).

require "digest"
require "net/http"
require "securerandom"
require "uri"

raise "Active Storage is not S3 (got #{ActiveStorage::Blob.service.class.name})" unless Pwpush::Multipart.s3_service?
raise "Multipart not available" unless Pwpush::Multipart.available?

client = ActiveStorage::Blob.service.client.client
bucket = ActiveStorage::Blob.service.bucket.name
begin
  client.put_bucket_cors(
    bucket: bucket,
    cors_configuration: {
      cors_rules: [
        {
          allowed_headers: ["*"],
          allowed_methods: ["GET", "PUT", "HEAD"],
          allowed_origins: ["*"],
          expose_headers: ["ETag", "etag"],
          max_age_seconds: 3600
        }
      ]
    }
  )
rescue Aws::S3::Errors::ServiceError => error
  warn "Could not set bucket CORS (#{error.message}). Browser PUTs need MINIO_API_CORS_ALLOW_ORIGIN or a CORS rule that exposes ETag."
end
begin
  client.put_bucket_lifecycle_configuration(
    bucket: bucket,
    lifecycle_configuration: {
      rules: [
        {
          id: "abort-incomplete-multipart-uploads",
          status: "Enabled",
          prefix: "",
          abort_incomplete_multipart_upload: {days_after_initiation: 1}
        }
      ]
    }
  )
rescue Aws::S3::Errors::ServiceError => error
  warn "Could not set abort-incomplete-multipart lifecycle (#{error.message})."
end

user = User.find_or_initialize_by(email: "minio-e2e@example.org")
if user.new_record?
  user.password = "password12345"
  user.password_confirmation = "password12345"
  user.confirmed_at = Time.current if user.respond_to?(:confirmed_at)
  user.save!
end

part_size = Pwpush::Multipart.part_size_bytes
payload = SecureRandom.random_bytes((part_size * 2) + 2.megabytes)
digest = Digest::SHA256.hexdigest(payload)
filename = "minio-e2e-#{SecureRandom.hex(4)}.bin"
tmpdir = Rails.root.join("tmp")
FileUtils.mkdir_p(tmpdir)
file_path = tmpdir.join(filename)
File.binwrite(file_path, payload)

def put_part(url, body)
  uri = URI.parse(url)
  http = Net::HTTP.new(uri.host, uri.port)
  http.use_ssl = uri.scheme == "https"
  request = Net::HTTP::Put.new(uri)
  request.body = body
  response = http.request(request)
  raise "PUT #{uri} failed: #{response.code} #{response.body}" unless response.is_a?(Net::HTTPSuccess)

  etag = response["ETag"].to_s.delete_prefix('"').delete_suffix('"')
  raise "missing ETag from #{uri}" if etag.blank?

  etag
end

def parts_for(size, part_size)
  count = (size.to_f / part_size).ceil
  count.times.map do |index|
    start = index * part_size
    finish = [start + part_size, size].min
    {number: index + 1, start: start, finish: finish}
  end
end

puts "== Multipart upload (#{payload.bytesize} bytes, part_size=#{part_size}) =="
session = Pwpush::Multipart::Session.create!(
  user: user,
  filename: filename,
  byte_size: payload.bytesize,
  content_type: "application/octet-stream"
)
parts = parts_for(payload.bytesize, session.part_size)
etags = {}

# Resume: upload part 1, skip part 2, then upload remaining parts.
first = parts.first
signed = session.sign_parts([first[:number]])
etags[first[:number]] = put_part(signed[:parts].first[:url], payload.byteslice(first[:start], first[:finish] - first[:start]))
puts "  uploaded part #{first[:number]} (will resume remaining)"

parts.drop(1).each do |part|
  signed = session.sign_parts([part[:number]])
  etags[part[:number]] = put_part(signed[:parts].first[:url], payload.byteslice(part[:start], part[:finish] - part[:start]))
  puts "  uploaded part #{part[:number]}"
end

session.complete!(parts.map { |part| {part_number: part[:number], etag: etags[part[:number]]} })
puts "  completed #{session.blob.key}"

push = Push.create!(
  kind: :file,
  payload: "minio e2e",
  expire_after_days: 1,
  expire_after_views: 5,
  user: user,
  files: [session.blob.signed_id]
)
downloaded = push.files.first.download
raise "download size mismatch" unless downloaded.bytesize == payload.bytesize
raise "download digest mismatch" unless Digest::SHA256.hexdigest(downloaded) == digest
puts "  attached to push #{push.url_token} and verified SHA256 #{digest}"

puts "== Abort =="
abort_session = Pwpush::Multipart::Session.create!(
  user: user,
  filename: "abort-#{filename}",
  byte_size: payload.bytesize,
  content_type: "application/octet-stream"
)
abort_key = abort_session.blob.key
signed = abort_session.sign_parts([1])
put_part(signed[:parts].first[:url], payload.byteslice(0, abort_session.part_size))
abort_session.abort!
raise "aborted object still exists" if ActiveStorage::Blob.service.exist?(abort_key)
puts "  aborted #{abort_key}; object removed"

FileUtils.rm_f(file_path)
puts "OK"
