# frozen_string_literal: true

require "application_system_test_case"
require "tempfile"
require "fileutils"

class FilePushChunkedUiTest < ApplicationSystemTestCase
  setup do
    Settings.enable_file_pushes = true
    Rails.application.reload_routes!
    @user = users(:luca)
    login_as(@user, scope: :user)
    ForceChunkedChunkSize.bytes = 4096
    @files = [
      Rails.root.join("test/fixtures/files/test-file.txt"),
      Rails.root.join("test/fixtures/files/monkey.png")
    ]
  end

  teardown do
    ForceChunkedChunkSize.bytes = nil
    Settings.reload!
    Rails.application.reload_routes!
  end

  test "file form enables chunked uploads on local disk" do
    visit new_push_path(tab: "files")
    assert_selector "h5", text: "Add Files...", wait: 5
    assert_selector "[data-multi-upload-chunked-enabled-value='true']"
    assert_selector "[data-multi-upload-multipart-enabled-value='false']"
  end

  test "multi-file chunked upload attaches every selected file" do
    visit new_push_path(tab: "files")
    assert_selector "h5", text: "Add Files...", wait: 5

    attach_file "push_files", @files.map(&:to_s), make_visible: true
    assert_selector ".selected-file", text: "test-file.txt", wait: 5
    assert_selector ".selected-file", text: "monkey.png", wait: 5

    click_button "Push It!"
    assert_text "Push Created", wait: 30

    click_link "View This Push"
    click_link "Click Here to Proceed" if page.has_link?("Click Here to Proceed", wait: 3)
    assert_text "Attached Files", wait: 10
    assert_text "test-file.txt"
    assert_text "monkey.png"
    assert_selector "a.list-group-item.list-group-item-action", count: 2
  end

  test "form attaches a below-threshold file with a chunked file in one push" do
    small = Rails.root.join("test/fixtures/files/test-file.txt")
    large = Rails.root.join("test/fixtures/files/monkey.png")
    assert_operator File.size(small), :<, ForceChunkedChunkSize.bytes
    assert_operator File.size(large), :>=, ForceChunkedChunkSize.bytes

    visit new_push_path(tab: "files")
    assert_selector "[data-multi-upload-chunked-enabled-value='true']"
    attach_file "push_files", [small, large].map(&:to_s), make_visible: true
    assert_selector ".selected-file", text: "test-file.txt", wait: 5
    assert_selector ".selected-file", text: "monkey.png", wait: 5

    click_button "Push It!"
    assert_text "Push Created", wait: 30

    click_link "View This Push"
    click_link "Click Here to Proceed" if page.has_link?("Click Here to Proceed", wait: 3)
    assert_text "Attached Files", wait: 10
    assert_text "test-file.txt"
    assert_text "monkey.png"
    assert_selector "a.list-group-item.list-group-item-action", count: 2

    push = Push.order(:created_at).last
    assert_equal 2, push.files.count
    names = push.files.map { |file| file.filename.to_s }
    assert_includes names, "test-file.txt"
    assert_includes names, "monkey.png"
  end

  test "chunked uploader stores refreshed tokens per file not globally" do
    ForceChunkedChunkSize.bytes = 8
    visit new_push_path(tab: "files")
    assert_selector "[data-multi-upload-chunked-enabled-value='true']", wait: 5

    page.driver.browser.manage.timeouts.script_timeout = 30
    result = page.evaluate_async_script(<<~JS)
      const callback = arguments[arguments.length - 1]
      const map = JSON.parse(document.querySelector('script[type="importmap"]').textContent)
      const url = map.imports.chunked_upload
      import(url).then(async ({ ChunkedUploader, fileKey }) => {
        const el = document.querySelector("[data-controller~='multi-upload']")
        const uploader = new ChunkedUploader({
          createUrl: el.dataset.multiUploadChunkedCreateUrlValue,
          statusUrl: el.dataset.multiUploadChunkedStatusUrlValue,
          chunksUrl: el.dataset.multiUploadChunkedChunksUrlValue,
          completeUrl: el.dataset.multiUploadChunkedCompleteUrlValue,
          abortUrl: el.dataset.multiUploadChunkedAbortUrlValue
        })
        const fileA = new File([new Uint8Array(16).fill(97)], "alpha.bin", {
          type: "application/octet-stream",
          lastModified: 1
        })
        const fileB = new File([new Uint8Array(16).fill(98)], "beta.bin", {
          type: "application/octet-stream",
          lastModified: 2
        })
        const sessionA = { signed_id: "old-a" }
        const sessionB = { signed_id: "old-b" }
        uploader.adoptSignedId(sessionA, fileA, "token-a")
        uploader.adoptSignedId(sessionB, fileB, "token-b")
        uploader.adoptSignedId(sessionA, fileA, "token-a-refreshed")
        const prefix = "pwpush-chunked:"
        const stored = {
          a: sessionStorage.getItem(prefix + fileKey(fileA)),
          b: sessionStorage.getItem(prefix + fileKey(fileB))
        }
        const seen = []
        const poll = setInterval(() => {
          seen.push(Object.keys(sessionStorage).filter((key) => key.startsWith(prefix)))
        }, 10)
        let uploads
        try {
          uploads = await Promise.all([
            uploader.start(fileA, 8),
            uploader.start(fileB, 8)
          ])
        } finally {
          clearInterval(poll)
        }
        callback({
          keysDiffer: fileKey(fileA) !== fileKey(fileB),
          sessionA: sessionA.signed_id,
          sessionB: sessionB.signed_id,
          stored,
          maxStoredKeys: seen.reduce((max, keys) => Math.max(max, keys.length), 0),
          signedA: uploads[0].signed_id,
          signedB: uploads[1].signed_id,
          completedA: uploads[0].completed,
          completedB: uploads[1].completed
        })
      }).catch((error) => callback({ error: String(error && error.message ? error.message : error) }))
    JS

    assert_nil result["error"], result["error"]
    assert result["keysDiffer"]
    assert_equal "token-a-refreshed", result["sessionA"]
    assert_equal "token-b", result["sessionB"]
    assert_equal "token-a-refreshed", result["stored"]["a"]
    assert_equal "token-b", result["stored"]["b"]
    assert_operator result["maxStoredKeys"].to_i, :>=, 2
    assert result["completedA"]
    assert result["completedB"]
    assert_not_equal result["signedA"], result["signedB"]
    blob_a = ActiveStorage::Blob.find_signed(result["signedA"])
    blob_b = ActiveStorage::Blob.find_signed(result["signedB"])
    assert_equal "alpha.bin", blob_a.filename.to_s
    assert_equal "beta.bin", blob_b.filename.to_s
    assert_equal "a" * 16, blob_a.download
    assert_equal "b" * 16, blob_b.download
  end

  test "pause and resume a chunked upload then attach the file" do
    file = Tempfile.new(["chunked", ".bin"])
    file.binmode
    file.write("P" * 64.kilobytes)
    file.flush

    visit new_push_path(tab: "files")
    attach_file "push_files", file.path, make_visible: true
    assert_selector ".selected-file", wait: 5

    click_button "Push It!"
    assert_selector ".chunked-pause", wait: 5
    find(".chunked-pause").click
    assert_selector ".chunked-resume", wait: 5
    find(".chunked-resume").click
    assert_text "Push Created", wait: 30

    click_link "View This Push"
    click_link "Click Here to Proceed" if page.has_link?("Click Here to Proceed", wait: 3)
    assert_text "Attached Files", wait: 10
  ensure
    file&.close
    file&.unlink
  end

  test "multi-file submit shows pending cards for queued files" do
    files = Array.new(3) do |index|
      file = Tempfile.new(["pending-#{index}", ".bin"])
      file.binmode
      file.write(index.to_s * 128.kilobytes)
      file.flush
      file
    end

    visit new_push_path(tab: "files")
    attach_file "push_files", files.map(&:path), make_visible: true
    assert_selector ".selected-file", count: 3, wait: 5

    click_button "Push It!"
    assert_selector "#progress-bars .list-group-item", count: 3, wait: 5
    assert_selector ".chunked-pause", count: 1
    assert_selector ".upload-cancel", count: 1
    assert_selector ".upload-pending", minimum: 2
    assert_no_selector "#progress-multipart-1 .chunked-pause"
    assert_no_selector "#progress-multipart-2 .upload-cancel"

    FileUtils.mkdir_p("/opt/cursor/artifacts")
    page.save_screenshot("/opt/cursor/artifacts/chunked-multifile-pending-active.png") # rubocop:disable Lint/Debugger

    assert_text "Push Created", wait: 30
  ensure
    files&.each do |file|
      file.close
      file.unlink
    end
  end

  test "canceling a chunked upload resets the form" do
    files = Array.new(2) do |index|
      file = Tempfile.new(["chunked-cancel-#{index}", ".bin"])
      file.binmode
      file.write("C" * 64.kilobytes)
      file.flush
      file
    end

    visit new_push_path(tab: "files")
    attach_file "push_files", files.map(&:path), make_visible: true
    assert_selector ".selected-file", count: 2, wait: 5

    click_button "Push It!"
    assert_selector ".upload-cancel", wait: 5
    assert_selector "#progress-bars .list-group-item", count: 2
    find(".upload-cancel").click

    assert_no_selector "#progress-bars .progress-bar", wait: 5
    assert_no_selector ".progress-bar.bg-danger"
    assert_selector "#file-size-error.d-none", visible: :all
    assert_equal "", find("#file-size-error", visible: :all).text
    assert find("#selected-files").visible?
    assert_selector "#selected-files .selected-file", count: 2
    assert_button "Push It!", disabled: false
    assert_no_selector 'input[type="hidden"][name="push[files][]"]', visible: :all
  ensure
    files&.each do |file|
      file.close
      file.unlink
    end
  end
end
