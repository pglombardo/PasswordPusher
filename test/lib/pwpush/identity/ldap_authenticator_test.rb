# frozen_string_literal: true

require "test_helper"

begin
  require "net/ldap"
  PWPUSH_NET_LDAP_GEM_AVAILABLE = true
rescue LoadError
  PWPUSH_NET_LDAP_GEM_AVAILABLE = false
end

# `net-ldap` is a real Gemfile dependency now. The PWPUSH_NET_LDAP_GEM_AVAILABLE guard stays for
# environments that haven't run `bundle install` yet -- in that case only the two no-gem
# fallback-path tests below run; everything else (and real binds against the dev OpenLDAP from
# Fase 0) was exercised for real once the gem was actually installed. See
# docs/specs/0001-ldap-saml-sso-rbac.md and [[project_pwpush_identity_rbac_spec]] in memory for
# how that validation happened.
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

  # Fase 4 pentest finding: resolve_user_dn used to build its filter with Net::LDAP::Filter.eq,
  # which net-ldap's own doc comment says "does not perform any escaping" -- a crafted username
  # (fully attacker-controlled, from the login form) could inject extra filter syntax. Fixed by
  # switching to .equals (escaping). This stubs the LDAP connection to capture the filter actually
  # sent, rather than asserting on net-ldap's escaping in isolation, so a regression (switching
  # back to .eq) fails this test.
  test "escapes LDAP special characters in the username before searching, so it cannot inject extra filter syntax" do
    skip "net-ldap gem is not installed" unless PWPUSH_NET_LDAP_GEM_AVAILABLE

    captured_filter = nil
    fake_connection = Object.new
    fake_connection.define_singleton_method(:search) do |**kwargs|
      captured_filter = kwargs[:filter]
      nil
    end

    Net::LDAP.stub(:new, fake_connection) do
      Pwpush::Identity::LdapAuthenticator.new(@setting).authenticate(username: "*)(uid=*", password: "whatever")
    end

    assert_not_nil captured_filter
    assert_equal "(uid=\\2A\\29\\28uid=\\2A)", captured_filter.to_rfc2254
  end
end
