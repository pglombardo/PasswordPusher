# frozen_string_literal: true

require "application_system_test_case"

# Screen readers need a name for every form control and button (WCAG 2.1 SC 4.1.2).
# The expiry sliders had no label, and the secret URL's copy button had only an
# icon and an `alt` attribute, which buttons don't support.
class FormAccessibilityLabelsTest < ApplicationSystemTestCase
  setup do
    Settings.enable_password_pushes = true
    Rails.application.reload_routes!
    @user = users(:giuliana)
    login_as(@user, scope: :user)

    @push = pushes(:test_push)
    @push.update(payload: "SecretContent123", expired: false)
  end

  teardown do
    Settings.reload!
    Rails.application.reload_routes!
  end

  test "expiry sliders on the password form have labels" do
    visit new_push_path(tab: "text", locale: "en")

    days = find("#push_expire_after_days", visible: :all)
    views = find("#push_expire_after_views", visible: :all)

    assert_equal "Expiration in days", find("label[for='push_expire_after_days']", visible: :all).text(:all).strip
    assert_equal "Expiration in views", find("label[for='push_expire_after_views']", visible: :all).text(:all).strip
    assert days.visible?
    assert views.visible?
  end

  test "secret URL copy button has an accessible name" do
    visit preview_push_path(@push, locale: "en")

    button = find("#secret_url ~ button[data-action='click->copy#miniCopyToClipboard']")
    assert_equal "Copy to Clipboard", button["aria-label"]
    assert_nil button["alt"]
  end
end
