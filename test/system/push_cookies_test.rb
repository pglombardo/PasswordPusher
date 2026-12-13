# frozen_string_literal: true

require "application_system_test_case"

class PushCookiesTest < ApplicationSystemTestCase
  setup do
    Settings.enable_password_pushes = true
    Settings.mail.smtp_address = "smtp.example.com"
    Rails.application.reload_routes!
    @user = users(:luca)
    login_as(@user, scope: :user)
  end

  teardown do
    Settings.reload!
    Rails.application.reload_routes!
  end

  test "password form has correct stimulus targets and values" do
    visit new_push_path(tab: "text")

    # Check that the cookie save link exists
    assert_selector "#cookie-save a"
    assert_text "Save the above settings as the page default."

    # Verify the container has the correct data attributes
    assert_selector "div.container[data-controller='knobs pwgen passwords form']"

    # Check knobs attributes using JavaScript
    container_data = evaluate_script("document.querySelector('div.container[data-controller=\"knobs pwgen passwords form\"]').dataset")

    # Check tab name and language values
    assert_equal "password", container_data["knobsTabNameValue"]
    assert_equal "Save", container_data["knobsLangSaveValue"]
    assert_equal "Saved!", container_data["knobsLangSavedValue"]

    click_button "Show / Hide"
    assert_selector "#additionalOptionsCollapse.show"

    # Check form elements have correct knobs targets
    assert_equal "retrievalStepCheckbox", find("#push_retrieval_step")["data-knobs-target"]
    assert_equal "deletableByViewerCheckbox", find("#push_deletable_by_viewer")["data-knobs-target"]
    assert_equal "notifyRecipientsCheckbox", find("#push_notify_recipients")["data-knobs-target"]
    assert_equal "authenticatedRecipientsCheckbox", find("#push_authenticated_recipients")["data-knobs-target"]
  end

  test "saving settings persists when revisiting password page" do
    visit new_push_path(tab: "text")

    click_button "Show / Hide"
    assert_selector "#additionalOptionsCollapse.show"

    # Get the default values for comparison
    default_days = evaluate_script("document.querySelector('#push_expire_after_days').value")
    default_views = evaluate_script("document.querySelector('#push_expire_after_views').value")
    default_retrieval_step = find("#push_retrieval_step").checked?
    default_deletable_by_viewer = find("#push_deletable_by_viewer").checked?
    default_notify_recipients = find("#push_notify_recipients").checked?
    default_authenticated_recipients = find("#push_authenticated_recipients").checked?

    # Set custom values (different from defaults)
    custom_days = (default_days.to_i + 3).to_s
    custom_views = (default_views.to_i + 2).to_s

    # Change form values
    execute_script("
      document.querySelector('#push_expire_after_days').value = #{custom_days};
      document.querySelector('#push_expire_after_days').dispatchEvent(new Event('input'));
      document.querySelector('#push_expire_after_views').value = #{custom_views};
      document.querySelector('#push_expire_after_views').dispatchEvent(new Event('input'));
    ")

    # Toggle checkboxes to opposite of default values
    if default_retrieval_step
      uncheck "push_retrieval_step"
    else
      check "push_retrieval_step"
    end

    if default_deletable_by_viewer
      uncheck "push_deletable_by_viewer"
    else
      check "push_deletable_by_viewer"
    end

    if default_notify_recipients
      uncheck "push_notify_recipients"
    else
      check "push_notify_recipients"
    end

    if default_authenticated_recipients
      uncheck "push_authenticated_recipients"
    else
      check "push_authenticated_recipients"
    end

    # Save the settings
    find("#cookie-save a").click

    # Verify the save confirmation appears
    assert_text "Saved!", wait: 5

    # Navigate away and then revisit the page
    visit root_path
    visit new_push_path(tab: "text")

    click_button "Show / Hide"
    assert_selector "#additionalOptionsCollapse.show"

    # Verify the saved values are restored
    assert_equal custom_days, evaluate_script("document.querySelector('#push_expire_after_days').value")
    assert_equal custom_views, evaluate_script("document.querySelector('#push_expire_after_views').value")
    assert_equal !default_retrieval_step, find("#push_retrieval_step").checked?
    assert_equal !default_deletable_by_viewer, find("#push_deletable_by_viewer").checked?
    assert_equal !default_notify_recipients, find("#push_notify_recipients").checked?
    assert_equal !default_authenticated_recipients, find("#push_authenticated_recipients").checked?
  end
end
