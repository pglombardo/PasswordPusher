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

  test "canceling a chunked upload resets the form" do
    file = Tempfile.new(["chunked-cancel", ".bin"])
    file.binmode
    file.write("C" * 64.kilobytes)
    file.flush

    visit new_push_path(tab: "files")
    attach_file "push_files", file.path, make_visible: true
    assert_selector ".selected-file", wait: 5

    click_button "Push It!"
    assert_selector ".upload-cancel", wait: 5
    assert_selector "#progress-bars .progress-bar"
    find(".upload-cancel").click

    assert_no_selector "#progress-bars .progress-bar", wait: 5
    assert_no_selector ".progress-bar.bg-danger"
    assert_selector "#file-size-error.d-none", visible: :all
    assert_equal "", find("#file-size-error", visible: :all).text
    assert find("#selected-files").visible?
    assert_selector "#selected-files .selected-file"
    assert_button "Push It!", disabled: false

    FileUtils.mkdir_p("/opt/cursor/artifacts")
    page.save_screenshot("/opt/cursor/artifacts/chunked-cancel-reset.png") # rubocop:disable Lint/Debugger
  ensure
    file&.close
    file&.unlink
  end
end
