# frozen_string_literal: true

require "test_helper"
require "active_storage/engine"

class FilePushTest < ActiveSupport::TestCase
  include ActionDispatch::TestProcess

  setup do
    Settings.enable_file_pushes = true
  end

  teardown do
    Settings.reload!
  end

  test "should create file push with name" do
    file_push = Push.new(
      kind: "file",
      name: "Test File Push"
    )
    file = fixture_file_upload("monkey.png", "image/jpeg")
    file_push.files.attach(file)

    assert file_push.save
    assert_equal "Test File Push", file_push.name
  end

  test "should save file push without name" do
    file_push = Push.new(
      kind: "file"
    )
    file = fixture_file_upload("monkey.png", "image/jpeg")
    file_push.files.attach(file)

    assert file_push.save
    assert_equal "", file_push.name
  end

  test "should include name in json representation when owner is true" do
    file_push = Push.new(
      kind: "file",
      name: "Test File Push"
    )
    file = fixture_file_upload("monkey.png", "image/jpeg")
    file_push.files.attach(file)

    assert file_push.save

    json = JSON.parse(file_push.to_json({owner: true}))
    assert_equal "Test File Push", json["name"]
  end

  test "should not include name in json representation when owner is false" do
    file_push = Push.new(
      kind: "file",
      name: "Test File Push"
    )
    file = fixture_file_upload("monkey.png", "image/jpeg")
    file_push.files.attach(file)

    assert file_push.save

    json = JSON.parse(file_push.to_json({}))
    assert_nil json["name"]
  end

  test "cannot create a file push when logins are disabled" do
    Settings.disable_logins = true

    file_push = Push.new(kind: "file")
    file_push.files.attach(fixture_file_upload("monkey.png", "image/jpeg"))

    assert_not file_push.save
    assert_includes file_push.errors[:kind], I18n._("File pushes are unavailable while logins are disabled.")
  end

  test "can still create a file push when logins are enabled" do
    Settings.disable_logins = false

    file_push = Push.new(kind: "file")
    file_push.files.attach(fixture_file_upload("monkey.png", "image/jpeg"))

    assert file_push.save
  end
end
