# frozen_string_literal: true

require "test_helper"

begin
  require "net/ldap"
  PWPUSH_NET_LDAP_GEM_AVAILABLE = true
rescue LoadError
  PWPUSH_NET_LDAP_GEM_AVAILABLE = false
end

# As of this writing the `net-ldap` gem is not in the Gemfile (see
# docs/specs/0001-ldap-saml-sso-rbac.md, Fase 2 environment note), so every test below skips
# itself the moment it is (PWPUSH_NET_LDAP_GEM_AVAILABLE guard) -- they only cover the one thing
# that's actually verifiable without the gem: that every public method fails closed, with a
# clear, non-crashing error, rather than letting LoadError/NameError escape to the caller (which
# would otherwise try to reach a nonexistent "ldap.example.org" and hang/error on something
# unrelated to what these tests mean to check). Once `bundle add net-ldap` has been run for real,
# add new tests that stub Net::LDAP (or point at a real/dockerized LDAP server) to cover
# #authenticate and #test_connection's actual bind/search logic -- that part has never been
# exercised.
class Pwpush::Identity::LdapAuthenticatorTest < ActiveSupport::TestCase
  setup do
    @setting = AuthenticationSetting.current
    @setting.update!(
      ldap_enabled: true,
      ldap_host: "ldap.example.org",
      ldap_base_dn: "ou=people,dc=example,dc=org",
      ldap_bind_dn: "cn=svc,dc=example,dc=org",
      ldap_bind_password: "s3cr3t",
      ldap_uid_attribute: "uid",
      ldap_email_attribute: "mail"
    )
  end

  test "authenticate fails closed with a clear message when net-ldap is not installed" do
    skip "net-ldap gem is installed; this test only covers the no-gem fallback path" if PWPUSH_NET_LDAP_GEM_AVAILABLE

    result = Pwpush::Identity::LdapAuthenticator.new(@setting).authenticate(username: "alice", password: "whatever")

    assert_not result.success?
    assert_match(/net-ldap/, result.error)
  end

  test "authenticate rejects blank credentials before touching the network" do
    result = Pwpush::Identity::LdapAuthenticator.new(@setting).authenticate(username: "", password: "")

    assert_not result.success?
    assert_match(/blank/, result.error)
  end

  test "test_connection fails closed with a clear message when net-ldap is not installed" do
    skip "net-ldap gem is installed; this test only covers the no-gem fallback path" if PWPUSH_NET_LDAP_GEM_AVAILABLE

    result = Pwpush::Identity::LdapAuthenticator.test_connection(@setting)

    assert_not result.success?
    assert_match(/net-ldap/, result.error)
  end
end
