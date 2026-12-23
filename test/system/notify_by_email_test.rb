# frozen_string_literal: true

require "application_system_test_case"

class NotifyByEmailTest < ApplicationSystemTestCase
  include Devise::Test::IntegrationHelpers

  setup do
    Settings.mail.smtp_address = "smtp.example.com"

    @push = pushes(:test_push)
    @user = @push.user
    sign_in @user
  end

  teardown do
    Settings.reload!
  end

  test "preview page does not offer notify by email" do
    visit preview_push_path(@push)

    assert_no_text "Notify by Email"
    assert_no_selector "#notifyByEmailCollapse"
  end

  test "new push form still accepts auto-dispatch recipients" do
    visit new_push_path(tab: "text")

    assert_selector "input[name='push[notify_emails_to]']"
    assert_text "Recipients"
    assert_text "Email the link"
    assert_text "Verify before viewing"
  end
end
