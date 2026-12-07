# frozen_string_literal: true

require "test_helper"

begin
  require "onelogin/ruby-saml"
  PWPUSH_RUBY_SAML_GEM_AVAILABLE = true
rescue LoadError
  PWPUSH_RUBY_SAML_GEM_AVAILABLE = false
end

# `ruby-saml` is a real Gemfile dependency now; PWPUSH_RUBY_SAML_GEM_AVAILABLE only guards the
# two no-gem fallback-path tests below for an environment that hasn't run `bundle install` yet.
# #process_response's real signature/conditions/audience/destination/subject-confirmation
# validation (ruby-saml's own job, not re-tested here) and the NameID format allowlist were
# exercised for real against independently-signed fixtures -- see
# [[project_pwpush_identity_rbac_spec]] in memory for how. The tests below stub
# OneLogin::RubySaml::Response itself, so they cover only *this class's own* logic around that:
# passing expected_request_id through, and the replay guard (#claim_assertion_once!).
class Pwpush::Identity::SamlAuthenticatorTest < ActiveSupport::TestCase
  FakeSamlAttributes = Struct.new(:single, :multi_values) do
    def [](key) = single[key]

    def multi(key) = multi_values[key]

    def all = single
  end

  FakeSamlResponse = Struct.new(
    :valid, :name_id, :name_id_format, :assertion_id, :not_on_or_after, :attrs_single, :attrs_multi
  ) do
    def is_valid? = valid

    def errors = valid ? [] : ["stubbed failure"]

    def attributes
      FakeSamlAttributes.new(attrs_single, attrs_multi)
    end
  end

  # Keys match AuthenticationSetting's defaults (saml_attribute_email: "email",
  # saml_attribute_groups: "groups"), which @setting in the setup block below doesn't override.
  def stub_valid_saml_response(assertion_id: "_assertion-#{SecureRandom.hex(4)}", not_on_or_after: 5.minutes.from_now)
    FakeSamlResponse.new(
      true,
      "user@example.org",
      "urn:oasis:names:tc:SAML:1.1:nameid-format:emailAddress",
      assertion_id,
      not_on_or_after,
      {"email" => "user@example.org"},
      {"groups" => ["team-a"]}
    )
  end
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

    authn_request = Pwpush::Identity::SamlAuthenticator.new(@setting).authentication_request_url("https://pushes.example.org/callback")

    assert_nil authn_request
  end

  test "process_response fails closed with a clear message when ruby-saml is not installed" do
    skip "ruby-saml gem is installed; this test only covers the no-gem fallback path" if PWPUSH_RUBY_SAML_GEM_AVAILABLE

    result = Pwpush::Identity::SamlAuthenticator.new(@setting).process_response("fake-response", "https://pushes.example.org/callback")

    assert_not result.success?
    assert_match(/ruby-saml/, result.error)
  end

  test "process_response accepts an assertion once, then rejects it as a replay" do
    skip "ruby-saml gem is not installed" unless PWPUSH_RUBY_SAML_GEM_AVAILABLE

    fake_response = stub_valid_saml_response
    auth = Pwpush::Identity::SamlAuthenticator.new(@setting)

    OneLogin::RubySaml::Response.stub(:new, fake_response) do
      first = auth.process_response("irrelevant-here", "https://pushes.example.org/callback")
      assert first.success?

      second = auth.process_response("irrelevant-here", "https://pushes.example.org/callback")
      assert_not second.success?
      assert_match(/already been used/, second.error)
    end
  end

  test "process_response treats two different assertions as independent (not a false-positive replay)" do
    skip "ruby-saml gem is not installed" unless PWPUSH_RUBY_SAML_GEM_AVAILABLE

    auth = Pwpush::Identity::SamlAuthenticator.new(@setting)
    responses = [stub_valid_saml_response, stub_valid_saml_response]

    OneLogin::RubySaml::Response.stub(:new, -> (*) { responses.shift }) do
      first = auth.process_response("irrelevant-here", "https://pushes.example.org/callback")
      second = auth.process_response("irrelevant-here", "https://pushes.example.org/callback")

      assert first.success?
      assert second.success?
    end
  end

  test "process_response passes the expected request ID through to ruby-saml, for its own InResponseTo check" do
    skip "ruby-saml gem is not installed" unless PWPUSH_RUBY_SAML_GEM_AVAILABLE

    captured_options = nil
    auth = Pwpush::Identity::SamlAuthenticator.new(@setting)

    OneLogin::RubySaml::Response.stub(:new, ->(_response, options) {
      captured_options = options
      stub_valid_saml_response
    }) do
      auth.process_response("irrelevant-here", "https://pushes.example.org/callback", expected_request_id: "_some-request-id")
    end

    assert_equal "_some-request-id", captured_options[:matches_request_id]
  end

  # Fase 5: SAML Single Logout (SLO). Unlike #process_response's signature checks (real
  # signatures needed, see the file header comment), ruby-saml's Logoutresponse/SloLogoutrequest
  # parsers only check a Signature when one is present in :get_params -- the tests below never
  # pass that, so these run against the REAL ruby-saml builder/parser classes end-to-end, no
  # stubbing, same as an unsigned HTTP-Redirect-binding SLO deployment (the common case; signed
  # SLO is a Settings#security[:logout_requests_signed]/[:logout_responses_signed] opt-in this
  # class doesn't turn on).
  def slo_callback_url
    "https://pushes.example.org/users/auth/saml/slo/callback"
  end

  def saml_param_from(url, name)
    CGI.parse(URI.parse(url).query)[name].first
  end

  test "logout_request_url returns nil when SLO isn't configured" do
    skip "ruby-saml gem is not installed" unless PWPUSH_RUBY_SAML_GEM_AVAILABLE
    @setting.update!(saml_idp_slo_url: nil)

    assert_nil Pwpush::Identity::SamlAuthenticator.new(@setting).logout_request_url("user@example.org", slo_callback_url)
  end

  test "logout_request_url builds a real LogoutRequest pointing at the IdP's SLO endpoint, carrying the NameID and a uuid to stash" do
    skip "ruby-saml gem is not installed" unless PWPUSH_RUBY_SAML_GEM_AVAILABLE
    @setting.update!(saml_idp_slo_url: "https://idp.example.org/slo")

    logout_request = Pwpush::Identity::SamlAuthenticator.new(@setting).logout_request_url("user@example.org", slo_callback_url)

    assert logout_request.uuid.present?
    assert_match %r{\Ahttps://idp\.example\.org/slo}, logout_request.url
    assert saml_param_from(logout_request.url, "SAMLRequest").present?

    # Parse our own outbound request with ruby-saml's own parser for an incoming request, as the
    # IdP itself would, to confirm it's structurally real SAML -- not just a URL that looks right.
    settings = OneLogin::RubySaml::Settings.new.tap { |s| s.soft = true }
    parsed = OneLogin::RubySaml::SloLogoutrequest.new(saml_param_from(logout_request.url, "SAMLRequest"), settings: settings)
    assert_equal "user@example.org", parsed.name_id
    assert_equal logout_request.uuid, parsed.id
  end

  test "process_logout_response accepts a real, valid LogoutResponse from the IdP" do
    skip "ruby-saml gem is not installed" unless PWPUSH_RUBY_SAML_GEM_AVAILABLE
    @setting.update!(saml_idp_slo_url: "https://idp.example.org/slo")
    auth = Pwpush::Identity::SamlAuthenticator.new(@setting)
    settings = auth.send(:saml_settings, slo_callback_url)

    response_url = OneLogin::RubySaml::SloLogoutresponse.new.create(settings, "_the-request-id")
    saml_response = saml_param_from(response_url, "SAMLResponse")

    result = auth.process_logout_response(saml_response, slo_callback_url, expected_request_id: "_the-request-id")

    assert result.success?
  end

  test "process_logout_response fails when InResponseTo doesn't match the request ID we sent" do
    skip "ruby-saml gem is not installed" unless PWPUSH_RUBY_SAML_GEM_AVAILABLE
    @setting.update!(saml_idp_slo_url: "https://idp.example.org/slo")
    auth = Pwpush::Identity::SamlAuthenticator.new(@setting)
    settings = auth.send(:saml_settings, slo_callback_url)

    response_url = OneLogin::RubySaml::SloLogoutresponse.new.create(settings, "_a-different-request-id")
    saml_response = saml_param_from(response_url, "SAMLResponse")

    result = auth.process_logout_response(saml_response, slo_callback_url, expected_request_id: "_the-request-id")

    assert_not result.success?
    assert_match(/InResponseTo/, result.error)
  end

  test "process_logout_request accepts a real, valid unsolicited LogoutRequest and builds a response_url back to the IdP" do
    skip "ruby-saml gem is not installed" unless PWPUSH_RUBY_SAML_GEM_AVAILABLE
    @setting.update!(saml_idp_slo_url: "https://idp.example.org/slo")
    auth = Pwpush::Identity::SamlAuthenticator.new(@setting)
    settings = auth.send(:saml_settings, slo_callback_url, name_id: "user@example.org")

    request_url = OneLogin::RubySaml::Logoutrequest.new.create(settings)
    saml_request = saml_param_from(request_url, "SAMLRequest")

    result = auth.process_logout_request(saml_request, slo_callback_url)

    assert result.success?
    assert_equal "user@example.org", result.name_id
    assert_match %r{\Ahttps://idp\.example\.org/slo}, result.response_url
    assert saml_param_from(result.response_url, "SAMLResponse").present?
  end
end
