# frozen_string_literal: true

require "test_helper"

class ExternalIdentityTest < ActiveSupport::TestCase
  setup do
    @user = users(:luca)
  end

  test "provider must be ldap, saml or oidc" do
    identity = ExternalIdentity.new(user: @user, provider: "not-a-real-provider", uid: "whatever")
    assert_not identity.valid?
    assert_includes identity.errors[:provider], "is not within the available options"

    identity.provider = "saml"
    assert identity.valid?

    identity.provider = "oidc"
    assert identity.valid?
  end

  test "uid is unique per provider, but may repeat across providers" do
    ExternalIdentity.create!(user: @user, provider: "saml", uid: "alice@example.org")

    duplicate = ExternalIdentity.new(user: users(:giuliana), provider: "saml", uid: "alice@example.org")
    assert_not duplicate.valid?
    assert_includes duplicate.errors[:uid], "has already been taken"

    different_provider = ExternalIdentity.new(user: users(:giuliana), provider: "ldap", uid: "alice@example.org")
    assert different_provider.valid?
  end

  test "stores raw_info for debugging/audit" do
    identity = ExternalIdentity.create!(
      user: @user,
      provider: "ldap",
      uid: "uid=alice,ou=people,dc=pwpush,dc=test",
      raw_info: {"memberOf" => ["pwpush-xpto"]}
    )

    assert_equal({"memberOf" => ["pwpush-xpto"]}, identity.reload.raw_info)
  end
end
