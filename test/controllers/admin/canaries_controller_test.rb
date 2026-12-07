# frozen_string_literal: true

require "test_helper"

module Admin
  class CanariesControllerTest < ActionDispatch::IntegrationTest
    include Devise::Test::IntegrationHelpers

    setup do
      @admin = users(:mr_admin)
      sign_in @admin
    end

    test "instance admin can plant a canary" do
      assert_difference("Push.where(is_canary: true).count", 1) do
        post admin_canaries_path, params: {push: {name: "AWS root creds (decoy)", payload: "AKIAFAKEFAKEFAKEFAKE"}}
      end

      canary = Push.where(is_canary: true).last
      assert_equal @admin, canary.user
      assert_not canary.deletable_by_viewer
      assert_redirected_to admin_canaries_path
    end

    test "a planted canary is never deletable by its viewer" do
      post admin_canaries_path, params: {push: {name: "decoy", payload: "bait"}}
      canary = Push.where(is_canary: true).last

      assert_equal false, canary.deletable_by_viewer
    end

    test "index lists existing canaries with their trigger counts" do
      canary = Push.create!(kind: "text", payload: "bait", is_canary: true, user: @admin)
      AuditLog.create!(kind: :view, push: canary, ip: "1.2.3.4")

      get admin_canaries_path

      assert_response :success
      assert_match(/1 time/, response.body)
    end

    test "instance admin can remove a canary" do
      canary = Push.create!(kind: "text", payload: "bait", is_canary: true, user: @admin)

      assert_difference("Push.where(is_canary: true).count", -1) do
        delete admin_canary_path(canary)
      end
    end

    test "a non-admin cannot access canaries" do
      sign_out @admin
      sign_in users(:luca)

      get admin_canaries_path

      assert_response :not_found
    end
  end
end
