# frozen_string_literal: true

require "application_system_test_case"
require "openssl"

# Real 1GB web upload. Not part of bin/ci — run with CHUNKED_E2E=1.
return unless ENV["CHUNKED_E2E"] == "1"

class FilePushChunkedE2eTest < ApplicationSystemTestCase
  E2E_BYTES = 1.gigabyte
  ARTIFACTS = "/opt/cursor/artifacts"

  setup do
    Settings.enable_file_pushes = true
    Rails.application.reload_routes!
    @user = users(:luca)
    login_as(@user, scope: :user)
    FileUtils.mkdir_p(ARTIFACTS)
    FileUtils.mkdir_p(Rails.root.join("tmp"))
    @payload_path = Rails.root.join("tmp/chunked-e2e-1gb.bin")
    write_payload unless File.size?(@payload_path) == E2E_BYTES
    @expected_sha = OpenSSL::Digest::SHA256.file(@payload_path).hexdigest
  end

  teardown do
    Settings.reload!
    Rails.application.reload_routes!
  end

  test "1GB chunked upload with pause, resume, and matching download" do
    visit new_push_path(tab: "files")
    assert_selector "[data-multi-upload-chunked-enabled-value='true']"
    assert_selector "h5", text: "Add Files...", wait: 5

    attach_file "push_files", @payload_path.to_s, make_visible: true
    assert_selector ".selected-file", wait: 5

    click_button "Push It!"
    assert_selector "#progress-bars .progress-bar", wait: 10
    assert_selector ".chunked-pause"
    assert_selector ".upload-cancel"
    page.save_screenshot("#{ARTIFACTS}/chunked-header-progress.png") # rubocop:disable Lint/Debugger

    find(".chunked-pause").click
    assert_selector ".chunked-resume", wait: 10
    page.save_screenshot("#{ARTIFACTS}/chunked-header-paused.png") # rubocop:disable Lint/Debugger

    find(".chunked-resume").click
    assert_text "Push Created", wait: 600
    page.save_screenshot("#{ARTIFACTS}/chunked-header-completed.png") # rubocop:disable Lint/Debugger

    click_link "View This Push"
    click_link "Click Here to Proceed" if page.has_link?("Click Here to Proceed", wait: 3)
    assert_text "Attached Files", wait: 10

    push = Push.order(:created_at).last
    blob = push.files.first
    stored_path = ActiveStorage::Blob.service.path_for(blob.key)
    assert_equal E2E_BYTES, File.size(stored_path)
    assert_equal @expected_sha, OpenSSL::Digest::SHA256.file(stored_path).hexdigest

    streamed = OpenSSL::Digest.new("SHA256")
    blob.download { |chunk| streamed.update(chunk) }
    assert_equal @expected_sha, streamed.hexdigest

    File.write("#{ARTIFACTS}/chunked-1gb-e2e.log", <<~LOG)
      bytes: #{E2E_BYTES}
      sha256: #{@expected_sha}
      blob_key: #{blob.key}
      stored_path: #{stored_path}
      checksum: #{blob.checksum}
      result: original, stored blob, and streamed download match
    LOG
  end

  private

  def write_payload
    block = "A" * 1.megabyte
    File.open(@payload_path, "wb") do |file|
      (E2E_BYTES / 1.megabyte).times { file.write(block) }
    end
  end
end
