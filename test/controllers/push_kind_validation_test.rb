# frozen_string_literal: true

require "test_helper"

class PushKindValidationTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  setup do
    Settings.enable_file_pushes = true
    Settings.enable_url_pushes = true
    Settings.enable_qr_pushes = true
  end

  teardown do
    Settings.reload!
  end

  test "create only accepts named kinds when allow_anonymous is disabled" do
    Settings.allow_anonymous = false

    Push.kinds.each_value do |value|
      assert_no_difference("Push.count") do
        post pushes_path, params: {push: {kind: value, payload: "https://example.com/"}}, as: :json
      end

      assert_redirected_to new_push_path
      assert_equal "That push type is not supported.", flash[:alert]
    end
  end

  test "create only accepts named kinds when allow_anonymous is enabled" do
    Settings.allow_anonymous = true

    [Push.kinds[:file], [Push.kinds[:text]], {name: "text"}, true].each do |value|
      assert_no_difference("Push.count") do
        post pushes_path, params: {push: {kind: value, payload: "secret"}}, as: :json
      end

      assert_redirected_to new_push_path
      assert_equal "That push type is not supported.", flash[:alert]
    end
  end

  test "API file pushes require authentication regardless of kind representation" do
    Settings.allow_anonymous = true

    assert_no_difference("Push.count") do
      post "/p.json", params: {password: {kind: Push.kinds[:file], payload: "secret"}}, as: :json
    end
    assert_includes [401, 302], response.status

    assert_no_difference("Push.count") do
      post "/api/v2/pushes", params: {push: {kind: Push.kinds[:file], payload: "secret"}}, as: :json
    end
    assert_includes [401, 302], response.status
  end
end
