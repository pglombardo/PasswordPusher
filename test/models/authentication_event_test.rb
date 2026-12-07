# frozen_string_literal: true

require "test_helper"

class AuthenticationEventTest < ActiveSupport::TestCase
  test "event must be one of the known kinds" do
    event = AuthenticationEvent.new(event: "oops")
    assert_not event.valid?
    assert_includes event.errors[:event], "is not within the available options"

    event.event = "login_success"
    assert event.valid?
  end

  test "provider is optional (e.g. config_change has none) but must be ldap, saml, oidc or local if present" do
    event = AuthenticationEvent.new(event: "config_change")
    assert event.valid?

    event.provider = "not-a-real-provider"
    assert_not event.valid?

    event.provider = "ldap"
    assert event.valid?

    event.provider = "oidc"
    assert event.valid?

    event.provider = "local"
    assert event.valid?
  end

  test "can be created without a user (e.g. a login_failure for an unknown uid)" do
    event = AuthenticationEvent.create!(event: "login_failure", provider: "ldap", uid: "jdoe", detail: "no such user")
    assert_nil event.user
  end
end
