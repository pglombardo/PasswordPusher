# frozen_string_literal: true

require "application_system_test_case"

class FilePushMultipartUiTest < ApplicationSystemTestCase
  setup do
    Settings.enable_file_pushes = true
    Rails.application.reload_routes!
    @user = users(:luca)
    login_as(@user, scope: :user)
  end

  teardown do
    Settings.reload!
    Rails.application.reload_routes!
  end

  test "file form shows selected files and over-limit states" do
    visit new_push_path(tab: "files")
    assert_selector "h5", text: "Add Files...", wait: 5
    assert_selector "[data-multi-upload-multipart-enabled-value='false']"

    attach_file "push_files", Rails.root.join("test/fixtures/files/monkey.png"), make_visible: true
    assert_selector ".selected-file", text: "monkey.png", wait: 5

    Settings.files.max_file_size = "1KB"
    visit new_push_path(tab: "files")
    attach_file "push_files", Rails.root.join("test/fixtures/files/monkey.png"), make_visible: true
    assert_selector "#file-size-error", visible: true, wait: 5
    assert_text "too large"
  end
end
