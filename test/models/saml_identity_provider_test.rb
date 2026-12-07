# frozen_string_literal: true

require "test_helper"

class SamlIdentityProviderTest < ActiveSupport::TestCase
  test "requires a name and a unique, slug-formatted slug" do
    provider = SamlIdentityProvider.new(name: "Acme", slug: "Not A Slug!")
    assert_not provider.valid?
    assert_includes provider.errors[:slug], "is not valid"

    provider.slug = "acme-corp"
    assert provider.valid?

    provider.save!
    duplicate = SamlIdentityProvider.new(name: "Acme Again", slug: "acme-corp")
    assert_not duplicate.valid?
    assert_includes duplicate.errors[:slug], "has already been taken"
  end

  test "saml fields are required only when saml_enabled is true" do
    provider = SamlIdentityProvider.new(name: "Acme", slug: "acme")
    assert provider.valid?

    provider.saml_enabled = true
    assert_not provider.valid?
    assert_includes provider.errors[:saml_idp_metadata_url], "cannot be left blank"
    assert_includes provider.errors[:saml_sp_entity_id], "cannot be left blank"

    provider.assign_attributes(saml_idp_metadata_url: "https://idp.acme.example/metadata", saml_sp_entity_id: "https://pushes.example.org/acme")
    assert provider.valid?
  end

  test "saml_ready?/saml_slo_ready? require enabled plus a fetched SSO URL/cert/SLO URL" do
    provider = SamlIdentityProvider.create!(
      name: "Acme", slug: "acme", saml_enabled: true,
      saml_idp_metadata_url: "https://idp.acme.example/metadata", saml_sp_entity_id: "https://pushes.example.org/acme"
    )
    assert_not provider.saml_ready?
    assert_not provider.saml_slo_ready?

    provider.update!(saml_idp_sso_url: "https://idp.acme.example/sso", saml_idp_cert: "cert")
    assert provider.saml_ready?
    assert_not provider.saml_slo_ready?

    provider.update!(saml_idp_slo_url: "https://idp.acme.example/slo")
    assert provider.saml_slo_ready?

    provider.update!(saml_enabled: false)
    assert_not provider.saml_ready?
    assert_not provider.saml_slo_ready?
  end
end
