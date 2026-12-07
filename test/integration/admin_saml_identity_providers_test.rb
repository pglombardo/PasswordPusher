# frozen_string_literal: true

require "test_helper"

class AdminSamlIdentityProvidersTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  test "not available to unauthenticated or non-admin users" do
    get admin_saml_identity_providers_path
    assert_response :not_found

    sign_in users(:luca)
    get admin_saml_identity_providers_path
    assert_response :not_found
  end

  test "an admin who is not the owner gets 403, same as /admin/authentication" do
    admin = users(:two)
    admin.update!(instance_role: "admin")
    sign_in admin

    get admin_saml_identity_providers_path
    assert_response :forbidden
  end

  test "the owner can list, create, edit and delete a SAML identity provider" do
    sign_in users(:mr_admin)

    get admin_saml_identity_providers_path
    assert_response :success
    assert_select "a", text: "New provider"

    assert_difference -> { SamlIdentityProvider.count }, 1 do
      post admin_saml_identity_providers_path, params: {
        saml_identity_provider: {
          name: "Acme Corp", slug: "acme-corp", saml_enabled: true,
          saml_idp_metadata_url: "https://idp.acme.example/metadata",
          saml_sp_entity_id: "https://pushes.example.org/acme"
        }
      }
    end
    assert_response :redirect
    provider = SamlIdentityProvider.find_by!(slug: "acme-corp")
    assert_not provider.saml_ready?

    get edit_admin_saml_identity_provider_path(provider)
    assert_response :success
    assert_select "code", text: /acme-corp/

    patch admin_saml_identity_provider_path(provider), params: {saml_identity_provider: {name: "Acme Corp Renamed"}}
    assert_response :redirect
    assert_equal "Acme Corp Renamed", provider.reload.name

    assert_difference -> { SamlIdentityProvider.count }, -1 do
      delete admin_saml_identity_provider_path(provider)
    end
    assert_response :redirect
  end

  test "creating a provider with an invalid slug re-renders the form with an error" do
    sign_in users(:mr_admin)

    assert_no_difference -> { SamlIdentityProvider.count } do
      post admin_saml_identity_providers_path, params: {saml_identity_provider: {name: "Acme", slug: "Not A Slug!"}}
    end
    assert_response :unprocessable_entity
    assert_select ".alert-danger"
  end

  test "fetch_metadata stores the fetched SSO URL, SLO URL and certificate" do
    sign_in users(:mr_admin)
    provider = SamlIdentityProvider.create!(
      name: "Acme", slug: "acme", saml_enabled: true,
      saml_idp_metadata_url: "https://idp.acme.example/metadata", saml_sp_entity_id: "https://pushes.example.org/acme"
    )
    fake_result = Pwpush::Identity::SamlMetadataFetcher::Result.success(
      sso_url: "https://idp.acme.example/sso", slo_url: "https://idp.acme.example/slo", certificate: "fake-cert"
    )

    Pwpush::Identity::SamlMetadataFetcher.stub(:fetch, fake_result) do
      post fetch_metadata_admin_saml_identity_provider_path(provider)
    end

    assert_response :redirect
    provider.reload
    assert_equal "https://idp.acme.example/sso", provider.saml_idp_sso_url
    assert_equal "https://idp.acme.example/slo", provider.saml_idp_slo_url
    assert_equal "fake-cert", provider.saml_idp_cert
  end
end
