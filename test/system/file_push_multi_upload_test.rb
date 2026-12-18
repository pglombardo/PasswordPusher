# frozen_string_literal: true

require "application_system_test_case"
require_relative "../support/force_multipart_available"

class FilePushMultiUploadTest < ApplicationSystemTestCase
  setup do
    Settings.enable_file_pushes = true
    Rails.application.reload_routes!
    @user = users(:luca)
    login_as(@user, scope: :user)
    @files = [
      Rails.root.join("test/fixtures/files/test-file.txt"),
      Rails.root.join("test/fixtures/files/test-file-2.txt"),
      Rails.root.join("test/fixtures/files/monkey.png")
    ]
    @filenames = @files.map { |path| File.basename(path) }
  end

  teardown do
    ForceMultipartAvailable.enabled = false
    Settings.reload!
    Rails.application.reload_routes!
  end

  test "selecting several files in one picker action keeps one input per file" do
    visit new_push_path(tab: "files")
    assert_selector "h5", text: "Add Files...", wait: 5

    attach_file "push_files", @files.map(&:to_s), make_visible: true
    @filenames.each { |name| assert_selector ".selected-file", text: name, wait: 5 }
    assert_selector ".selected-file", count: 3
    assert_equal [1, 1, 1], selected_file_counts
  end

  test "adding files in multiple picker actions keeps one input per file" do
    visit new_push_path(tab: "files")
    assert_selector "h5", text: "Add Files...", wait: 5

    @files.each do |path|
      within(".file") { attach_file "push_files", path.to_s, make_visible: true }
      assert_selector ".selected-file", text: File.basename(path), wait: 5
    end

    assert_selector ".selected-file", count: 3
    assert_equal [1, 1, 1], selected_file_counts
  end

  test "selecting several files in one picker action attaches all of them with the multipart submit handler" do
    ForceMultipartAvailable.enabled = true
    visit new_push_path(tab: "files")
    assert_selector "[data-multi-upload-multipart-enabled-value='true']"
    assert_selector "h5", text: "Add Files...", wait: 5

    attach_file "push_files", @files.map(&:to_s), make_visible: true
    @filenames.each { |name| assert_selector ".selected-file", text: name, wait: 5 }
    assert_equal [1, 1, 1], selected_file_counts

    click_button "Push It!"
    assert_text "Push Created", wait: 20

    open_recipient_page
    assert_attached_files
  end

  test "adding files in multiple picker actions attaches all of them with the multipart submit handler" do
    ForceMultipartAvailable.enabled = true
    visit new_push_path(tab: "files")
    assert_selector "[data-multi-upload-multipart-enabled-value='true']"
    assert_selector "h5", text: "Add Files...", wait: 5

    @files.each do |path|
      within(".file") { attach_file "push_files", path.to_s, make_visible: true }
      assert_selector ".selected-file", text: File.basename(path), wait: 5
    end

    click_button "Push It!"
    assert_text "Push Created", wait: 20

    open_recipient_page
    assert_attached_files
  end

  test "selecting several files in one picker action attaches all of them without multipart" do
    visit new_push_path(tab: "files")
    assert_selector "[data-multi-upload-multipart-enabled-value='false']"
    assert_selector "h5", text: "Add Files...", wait: 5

    attach_file "push_files", @files.map(&:to_s), make_visible: true
    @filenames.each { |name| assert_selector ".selected-file", text: name, wait: 5 }

    click_button "Push It!"
    assert_text "Push Created", wait: 20

    open_recipient_page
    assert_attached_files
  end

  private

  def selected_file_counts
    page.evaluate_script(<<~JS)
      Array.from(document.querySelectorAll("#selected-files input[type=file]"))
        .map((input) => input.files.length)
    JS
  end

  def open_recipient_page
    click_link "View This Push"
    click_link "Click Here to Proceed" if page.has_link?("Click Here to Proceed", wait: 3)
    assert_text "Attached Files", wait: 10
  end

  def assert_attached_files
    @filenames.each { |name| assert_text name }
    assert_selector "a.list-group-item.list-group-item-action", count: @filenames.size
  end
end
