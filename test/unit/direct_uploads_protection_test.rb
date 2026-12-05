# frozen_string_literal: true

require "test_helper"
require "open3"
require "json"

class DirectUploadsProtectionTest < ActiveSupport::TestCase
  test "file-push creator and rate-limit callbacks are installed once" do
    assert_direct_upload_callbacks_installed_once
  end

  test "install is idempotent across repeated to_prepare" do
    Pwpush::DirectUploadsProtection.install!
    Pwpush::DirectUploadsProtection.install!

    assert_direct_upload_callbacks_installed_once
  end

  test "eager load keeps a single file-push creator and rate-limit callback" do
    Rails.application.eager_load!

    assert ActiveStorage::DirectUploadsController.include?(Pwpush::DirectUploadsProtection)
    assert_direct_upload_callbacks_installed_once
  end

  test "eager-loaded boot keeps callbacks once and rejects anonymous create" do
    script = <<~RUBY
      filters = ActiveStorage::DirectUploadsController._process_action_callbacks.map(&:filter)
      require_count = filters.count(:require_file_push_creator)
      rate_count = filters.count { |filter|
        filter.is_a?(Proc) && Array(filter.source_location).first.to_s.include?("rate_limiting.rb")
      }
      body = {
        blob: {
          filename: "payload.bin",
          byte_size: 1,
          checksum: "x",
          content_type: "application/octet-stream"
        }
      }.to_json
      env = Rack::MockRequest.env_for(
        "/pfb/direct_uploads",
        method: "POST",
        input: body,
        "CONTENT_TYPE" => "application/json",
        "HTTP_ACCEPT" => "application/json",
        "HTTP_HOST" => "www.example.com"
      )
      status, = Rails.application.call(env)
      puts({require_count: require_count, rate_count: rate_count, status: status}.to_json)
    RUBY

    stdout, stderr, status = Open3.capture3(
      {"CI" => "1", "RAILS_ENV" => "test", "SKIP_CSS_BUILD" => "1"},
      "bundle", "exec", "rails", "runner", script,
      chdir: Rails.root.to_s
    )

    assert status.success?, "eager-loaded runner failed: #{stderr}\n#{stdout}"
    result = JSON.parse(stdout.lines.last)
    assert_equal 1, result.fetch("require_count")
    assert_equal 1, result.fetch("rate_count")
    assert_equal 401, result.fetch("status")
  end

  private

  def assert_direct_upload_callbacks_installed_once
    filters = ActiveStorage::DirectUploadsController._process_action_callbacks.map(&:filter)
    assert_equal 1, filters.count(:require_file_push_creator)

    rate_limit_filters = filters.select do |filter|
      filter.is_a?(Proc) && Array(filter.source_location).first.to_s.include?("rate_limiting.rb")
    end
    assert_equal 1, rate_limit_filters.size
  end
end
