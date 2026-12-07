# frozen_string_literal: true

require "test_helper"

# Fase 5 Multi-IdP. Pwpush::Identity::SamlAuthenticator itself is completely unchanged by this
# feature and already covered by test/lib/pwpush/identity/saml_authenticator_test.rb and
# test/integration/saml_login_test.rb's real protocol round trips -- these tests stub it (same
# `SamlAuthenticator.stub(:new, fake_authenticator)` technique saml_login_test.rb uses) and focus
# on what's actually new: slug-based routing/404s, per-slug session scoping, and provider_key
# correctly keeping two providers' identities apart.
class SamlMultiIdpLoginTest < ActionDispatch::IntegrationTest
  teardown do
    Settings.reload!
  end

  def make_ready!(slug: "acme", name: "Acme Corp")
    SamlIdentityProvider.create!(
      name: name, slug: slug, saml_enabled: true,
      saml_idp_metadata_url: "https://idp.#{slug}.example/metadata",
      saml_sp_entity_id: "https://pushes.example.org/#{slug}",
      saml_idp_sso_url: "https://idp.#{slug}.example/sso",
      saml_idp_cert: "fake-cert"
    )
  end

  test "404s for an unknown slug, a disabled provider, or one that's enabled but never fetched metadata" do
    get user_saml_provider_session_path(slug: "does-not-exist")
    assert_response :not_found

    provider = make_ready!
    provider.update!(saml_idp_sso_url: nil, saml_idp_cert: nil)
    get user_saml_provider_session_path(slug: provider.slug)
    assert_response :not_found

    provider.update!(saml_idp_sso_url: "https://idp.acme.example/sso", saml_idp_cert: "fake-cert", saml_enabled: false)
    get user_saml_provider_session_path(slug: provider.slug)
    assert_response :not_found
  end

  test "the login page lists one button per ready provider, by name, and none for a disabled one" do
    ready = make_ready!(slug: "acme", name: "Acme Corp")
    not_ready = SamlIdentityProvider.create!(
      name: "Initech", slug: "initech", saml_enabled: true,
      saml_idp_metadata_url: "https://idp.initech.example/metadata", saml_sp_entity_id: "https://pushes.example.org/initech"
    )

    get new_user_session_path
    assert_select "a", text: "Sign in with Acme Corp"
    assert_select "a", text: "Sign in with Initech", count: 0

    assert ready.saml_ready?
    assert_not not_ready.saml_ready?
  end

  test "GET stashes a request id under a slug-scoped session key, independent of the singleton SAML flow" do
    provider = make_ready!
    fake_authenticator = Object.new
    fake_authenticator.define_singleton_method(:authentication_request_url) do |*|
      Pwpush::Identity::SamlAuthenticator::AuthnRequestUrl.new(url: "https://idp.acme.example/sso?SAMLRequest=x", uuid: "req-123")
    end

    Pwpush::Identity::SamlAuthenticator.stub(:new, fake_authenticator) do
      get user_saml_provider_session_path(slug: provider.slug)
    end

    assert_response :redirect
    assert_equal "req-123", session["saml_request_id:#{provider.slug}"]
    assert_nil session[:saml_request_id]
  end

  test "a successful callback provisions through JitProvisioner with this provider's slug as provider_key" do
    provider = make_ready!(slug: "acme")
    fake_result = Pwpush::Identity::SamlAuthenticator::Result.success(
      uid: "shared-nameid@example.org", email: "alice@acme.example.org", groups: [], raw_info: {}
    )
    fake_authenticator = Object.new
    fake_authenticator.define_singleton_method(:process_response) { |*| fake_result }

    assert_difference -> { User.count }, 1 do
      Pwpush::Identity::SamlAuthenticator.stub(:new, fake_authenticator) do
        post user_saml_provider_session_callback_path(slug: provider.slug), params: {SAMLResponse: "whatever"}
      end
    end

    identity = ExternalIdentity.find_by(provider: "saml", uid: "shared-nameid@example.org", provider_key: "acme")
    assert identity.present?
    assert_equal "alice@acme.example.org", identity.user.email
    assert_response :redirect
  end

  test "the same NameID from two different providers provisions two different users" do
    acme = make_ready!(slug: "acme", name: "Acme Corp")
    initech = make_ready!(slug: "initech", name: "Initech")

    fake_result = Pwpush::Identity::SamlAuthenticator::Result.success(
      uid: "shared-nameid@example.org", email: "person-a@acme.example.org", groups: [], raw_info: {}
    )
    fake_authenticator = Object.new
    fake_authenticator.define_singleton_method(:process_response) { |*| fake_result }

    Pwpush::Identity::SamlAuthenticator.stub(:new, fake_authenticator) do
      post user_saml_provider_session_callback_path(slug: acme.slug), params: {SAMLResponse: "whatever"}
    end

    # A different person at a different company, in a different browser session -- Devise's own
    # require_no_authentication (every Devise::SessionsController, including this one, gets it
    # for free) correctly refuses a second sign-in attempt from a session that's already
    # authenticated, same as it would for the singleton SAML flow, so this has to look like a
    # fresh browser, not the same one making a second request.
    reset!

    fake_result_2 = Pwpush::Identity::SamlAuthenticator::Result.success(
      uid: "shared-nameid@example.org", email: "person-b@initech.example.org", groups: [], raw_info: {}
    )
    fake_authenticator_2 = Object.new
    fake_authenticator_2.define_singleton_method(:process_response) { |*| fake_result_2 }

    Pwpush::Identity::SamlAuthenticator.stub(:new, fake_authenticator_2) do
      post user_saml_provider_session_callback_path(slug: initech.slug), params: {SAMLResponse: "whatever"}
    end

    identities = ExternalIdentity.where(provider: "saml", uid: "shared-nameid@example.org")
    assert_equal 2, identities.count
    assert_not_equal identities.first.user, identities.second.user
  end

  test "disable_logins blocks a new Multi-IdP SAML session, same as the singleton one" do
    provider = make_ready!
    Settings.disable_logins = true

    get user_saml_provider_session_path(slug: provider.slug)
    assert_response :not_found
  end
end
