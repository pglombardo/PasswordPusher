# frozen_string_literal: true

require "test_helper"

class FilePushRetrievalTest < ActionDispatch::IntegrationTest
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

  def test_anonymous_retrieval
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

    #################################################
    # Sign out to test anonymous retrieval
    #################################################
    sign_out :user

    # File Push page accessible anonymously?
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

    # Is Preliminary page accessible anonymously?
    get "#{request.url}/r"
    assert_response :success

    links = css_select "a"
    assert(links)
    assert_equal 1, links.length
    assert_equal "Click Here to Proceed", links.first.content
  end

  def test_anonymous_recipient_can_follow_blob_download_link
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
    show_url = request.url.sub("/preview", "")

    sign_out :user
    get show_url
    assert_response :success

    download_link = css_select("a.list-group-item.list-group-item-action").first
    assert download_link
    href = download_link["href"]
    assert href.present?

    uri = URI.parse(href)
    path = uri.query.present? ? "#{uri.path}?#{uri.query}" : uri.path
    get path
    assert_includes [200, 302], @response.status
  end
end
