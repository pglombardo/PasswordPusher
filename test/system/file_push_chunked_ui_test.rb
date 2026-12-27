# frozen_string_literal: true

require "application_system_test_case"
require "tempfile"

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
    assert_selector "#chunked-pause", wait: 5
    find("#chunked-pause").click
    assert_selector "#chunked-resume", wait: 5
    find("#chunked-resume").click
    assert_text "Push Created", wait: 30

    click_link "View This Push"
    click_link "Click Here to Proceed" if page.has_link?("Click Here to Proceed", wait: 3)
    assert_text "Attached Files", wait: 10
  ensure
    file&.close
    file&.unlink
  end
end
