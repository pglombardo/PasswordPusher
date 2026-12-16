# frozen_string_literal: true

require "test_helper"

class FilePushCreationTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  setup do
    Settings.enable_file_pushes = true
    Rails.application.reload_routes!
    @luca = users(:luca)
    sign_in @luca
  end

  teardown do
    Settings.reload!
    Rails.application.reload_routes!
  end

  def test_textarea_has_safeties
    get new_push_path(tab: "files")
    assert_response :success
    assert response.body.include?("You can upload up to")

    # Validate some elements
    text_area = css_select "textarea#push_payload.form-control"

    assert text_area.attribute("spellcheck")
    assert text_area.attribute("spellcheck").value == "false"

    assert text_area.attribute("autocomplete")
    assert text_area.attribute("autocomplete").value == "off"

    file_input = css_select "input#push_files.form-control"

    assert file_input.attribute("required")
    assert file_input.attribute("required").value == "required"
  end

  def test_file_push_creation
    get new_push_path(tab: "files")
    assert_response :success

    post pushes_path, params: {
      push: {
        kind: "file",
        payload: "Message",
        files: [
          fixture_file_upload("monkey.png", "image/jpeg")
        ]
      }
    }
    assert_response :redirect

    # Preview page
    follow_redirect!
    assert_response :success
    assert_select "h2", "Push Created"

    # File Push page
    get request.url.sub("/preview", "")
    assert_response :success

    # Validate some elements
    p_tags = assert_select "p"
    assert p_tags[0].text == "The following message has been sent to you along with the files below."
    assert p_tags[1].text == "The message is blurred out.  Click below to reveal it."
    assert p_tags[2].text == "Attached Files"
    assert p_tags[3].text.include?("This secret link and all content will be deleted")

    # Assert that the right password is in the page
    download_link = css_select "a.list-group-item.list-group-item-action"
    assert(download_link)
    assert(download_link.first.content.include?("monkey.png"))
  end

  def test_file_push_creation_with_several_files
    post pushes_path, params: {
      push: {
        kind: "file",
        payload: "Message",
        files: [
          fixture_file_upload("test-file.txt", "text/plain"),
          fixture_file_upload("test-file-2.txt", "text/plain"),
          fixture_file_upload("monkey.png", "image/jpeg")
        ]
      }
    }
    assert_response :redirect

    follow_redirect!
    assert_response :success
    assert_select "h2", "Push Created"

    get request.url.sub("/preview", "")
    assert_response :success
    assert_select "p", "Attached Files"

    download_links = css_select "a.list-group-item.list-group-item-action"
    names = download_links.map(&:content)
    assert_equal 3, download_links.length
    assert names.any? { |name| name.include?("test-file.txt") }
    assert names.any? { |name| name.include?("test-file-2.txt") }
    assert names.any? { |name| name.include?("monkey.png") }
  end

  def test_file_push_creation_with_limits
    Settings.files.max_file_uploads = 1

    # Upload 1 file
    post pushes_path, params: {
      push: {
        kind: "file",
        payload: "Message",
        files: [
          fixture_file_upload("monkey.png", "image/jpeg")
        ]
      }
    }
    assert_response :redirect
    follow_redirect!
    assert_response :success
    assert_select "h2", "Push Created"

    # Upload 2 files should fail
    post pushes_path, params: {
      push: {
        kind: "file",
        payload: "Message",
        files: [
          fixture_file_upload("monkey.png", "image/jpeg"),
          fixture_file_upload("test-file.txt", "text/plain")
        ]
      }
    }
    assert_response :unprocessable_content
  end

  def test_ascii_8bit_message_creation
    get new_push_path(tab: "files")
    assert_response :success

    post pushes_path, params: {
      push: {
        kind: "file",
        payload: "æ ¼ ö ç ý",
        files: [
          fixture_file_upload("monkey.png", "image/jpeg")
        ]
      }
    }
    assert_response :redirect

    # Preview page
    follow_redirect!
    assert_response :success
    assert_select "h2", "Push Created"

    # File Push page
    get request.url.sub("/preview", "")
    assert_response :success

    # Validate some elements
    p_tags = assert_select "p"
    assert p_tags[0].text == "The following message has been sent to you along with the files below."
    assert p_tags[1].text == "The message is blurred out.  Click below to reveal it."
    assert p_tags[2].text == "Attached Files"
    assert p_tags[3].text.include?("This secret link and all content will be deleted")

    pre = css_select "pre"
    assert(pre)
    assert(pre.first.content.include?("æ ¼ ö ç ý"))

    # Assert that the right content is in the page
    download_link = css_select "a.list-group-item.list-group-item-action"
    assert(download_link)
    assert(download_link.first.content.include?("monkey.png"))
  end

  def test_deletable_by_viewer_enabled_or_not
    get new_push_path(tab: "files")
    assert_response :success

    # DELETABLE_PASSWORDS_ENABLED enables or disables the ability for users
    # to delete file_pushes when viewing

    deletable_checkbox = css_select "#push_deletable_by_viewer"
    assert(deletable_checkbox)

    found = Settings.files.enable_deletable_pushes
    deletable_checkbox.each do |item|
      found = true if item.content.include?("Allow users to delete this push once retrieved.")
    end
    assert found

    # Assert default value on form: DELETABLE_PASSWORDS_DEFAULT
    deletable_checkbox = css_select "input#push_deletable_by_viewer"
    assert(deletable_checkbox.length == 1)

    # DELETABLE_PASSWORDS_DEFAULT determines initial check state
    if Settings.files.deletable_pushes_default
      assert(deletable_checkbox.first.attributes["checked"].value == "checked")
    else
      assert(deletable_checkbox.first.attributes["checked"].nil?)
    end
  end

  def test_deletable_by_viewer_honored_when_true
    get new_push_path(tab: "files")
    assert_response :success

    post pushes_path, params: {
      push: {
        kind: "file",
        payload: "æ ¼ ö ç ý",
        deletable_by_viewer: true,
        files: [
          fixture_file_upload("monkey.png", "image/jpeg")
        ]
      }
    }
    assert_response :redirect

    follow_redirect!
    assert_response :success

    # File Push page
    get request.url.sub("/preview", "")
    assert_response :success

    delete_link = css_select "button.btn-danger"
    assert(delete_link.length == 1)
    assert(delete_link.children.last.text.include?("Delete This Secret Link Now"))
  end

  def test_deletable_by_viewer_falls_back_to_default
    get new_push_path(tab: "files")
    assert_response :success

    post pushes_path, params: {
      push: {
        kind: "file",
        payload: "æ ¼ ö ç ý",
        files: [
          fixture_file_upload("monkey.png", "image/jpeg")
        ]
      }
    }
    assert_response :redirect

    follow_redirect!
    assert_response :success

    # Password page
    get request.url.sub("/preview", "")
    assert_response :success

    delete_button = css_select "button.btn-danger"

    # HTML Form Checkboxes: when NOT checked the form attribute isn't submitted
    # at all so we set false - NOT deletable by viewers
    assert(delete_button.empty?)
  end
end
