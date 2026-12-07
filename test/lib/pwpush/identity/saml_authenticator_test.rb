# frozen_string_literal: true

require "test_helper"

begin
  require "onelogin/ruby-saml"
  PWPUSH_RUBY_SAML_GEM_AVAILABLE = true
rescue LoadError
  PWPUSH_RUBY_SAML_GEM_AVAILABLE = false
end

# Same situation as test/lib/pwpush/identity/ldap_authenticator_test.rb: `ruby-saml` is not in
# the Gemfile yet, so these tests only cover the fail-closed path and self-skip once the gem is
# installed. Once `bundle add ruby-saml` has been run for real, add tests that exercise
# #process_response against a real (or fixture) signed SAMLResponse -- that logic, including the
# NameID format allowlist (SPEC-0001 §4.7), has never been exercised.
class Pwpush::Identity::SamlAuthenticatorTest < ActiveSupport::TestCase
  setup do
    @setting = AuthenticationSetting.current
    @setting.update!(
      saml_enabled: true,
      saml_idp_metadata_url: "https://idp.example.org/metadata",
      saml_sp_entity_id: "https://pushes.example.org",
      saml_idp_sso_url: "https://idp.example.org/sso",
      saml_idp_cert: "fake-cert"
    )
  end

  test "authentication_request_url returns nil when ruby-saml is not installed" do
    skip "ruby-saml gem is installed; this test only covers the no-gem fallback path" if PWPUSH_RUBY_SAML_GEM_AVAILABLE

    url = Pwpush::Identity::SamlAuthenticator.new(@setting).authentication_request_url("https://pushes.example.org/callback")

    assert_nil url
  end

  test "process_response fails closed with a clear message when ruby-saml is not installed" do
    skip "ruby-saml gem is installed; this test only covers the no-gem fallback path" if PWPUSH_RUBY_SAML_GEM_AVAILABLE

    result = Pwpush::Identity::SamlAuthenticator.new(@setting).process_response("fake-response", "https://pushes.example.org/callback")

    assert_not result.success?
    assert_match(/ruby-saml/, result.error)
  end
end
