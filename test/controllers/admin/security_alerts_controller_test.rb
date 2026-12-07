# frozen_string_literal: true

require "test_helper"

module Admin
  class SecurityAlertsControllerTest < ActionDispatch::IntegrationTest
    include Devise::Test::IntegrationHelpers

    setup do
      @admin = users(:mr_admin)
      sign_in @admin
    end

    test "index lists alerts" do
      SecurityAlert.create!(kind: :multi_ip_access, details: "5 distinct IPs")

      get admin_security_alerts_path

      assert_response :success
      assert_match(/5 distinct IPs/, response.body)
    end

    test "resolve marks an alert resolved" do
      alert = SecurityAlert.create!(kind: :canary_triggered)

      post resolve_admin_security_alert_path(alert)

      assert alert.reload.resolved?
      assert_redirected_to admin_security_alerts_path
    end

    test "a non-admin cannot access security alerts" do
      sign_out @admin
      sign_in users(:luca)

      get admin_security_alerts_path

      assert_response :not_found
    end
  end
end
