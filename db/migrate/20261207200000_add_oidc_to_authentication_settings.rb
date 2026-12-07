# frozen_string_literal: true

# Fase 5: generic OIDC login, a third identity source alongside LDAP/SAML (SPEC-0001's Fase 5
# scope note). Same per-provider-prefixed-columns-on-the-singleton-row shape as ldap_*/saml_* --
# see CreateAuthenticationSettings for why. oidc_authorization_endpoint/oidc_token_endpoint/
# oidc_jwks_uri are populated by fetching oidc_issuer's own `.well-known/openid-configuration`
# (Pwpush::Identity::OidcDiscoveryFetcher), same "admin clicks Fetch, not a background job" shape
# as SAML's metadata fetch.
class AddOidcToAuthenticationSettings < ActiveRecord::Migration[8.1]
  def change
    add_column :authentication_settings, :oidc_enabled, :boolean, default: false, null: false
    add_column :authentication_settings, :oidc_issuer, :string
    add_column :authentication_settings, :oidc_client_id, :string
    add_column :authentication_settings, :oidc_client_secret, :text # encrypted at rest, see AuthenticationSetting
    add_column :authentication_settings, :oidc_authorization_endpoint, :string
    add_column :authentication_settings, :oidc_token_endpoint, :string
    add_column :authentication_settings, :oidc_jwks_uri, :string
    add_column :authentication_settings, :oidc_attribute_email, :string, default: "email"
    add_column :authentication_settings, :oidc_attribute_groups, :string, default: "groups"
  end
end
