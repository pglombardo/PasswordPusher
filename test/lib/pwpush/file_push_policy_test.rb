# frozen_string_literal: true

require "test_helper"

class Pwpush::FilePushPolicyTest < ActiveSupport::TestCase
  teardown do
    Settings.reload!
    ENV.delete("PWP_PUBLIC_GATEWAY")
  end

  test "available when file pushes are enabled and logins are on" do
    Settings.enable_file_pushes = true
    Settings.disable_logins = false

    assert Pwpush::FilePushPolicy.available?
  end

  test "unavailable when file pushes are disabled" do
    Settings.enable_file_pushes = false
    Settings.disable_logins = false

    assert_not Pwpush::FilePushPolicy.available?
  end

  test "unavailable when logins are disabled" do
    Settings.enable_file_pushes = true
    Settings.disable_logins = true

    # Creation/upload only — viewing existing file pushes is allowed separately.
    assert_not Pwpush::FilePushPolicy.available?
  end

  test "unavailable in public gateway mode" do
    Settings.enable_file_pushes = true
    Settings.disable_logins = false
    ENV["PWP_PUBLIC_GATEWAY"] = "true"

    assert_not Pwpush::FilePushPolicy.available?
  end

  test "file push creation requires login regardless of allow_anonymous" do
    Settings.allow_anonymous = true
    assert Pwpush::FilePushPolicy.creation_requires_login?

    Settings.allow_anonymous = false
    assert Pwpush::FilePushPolicy.creation_requires_login?
  end
end
