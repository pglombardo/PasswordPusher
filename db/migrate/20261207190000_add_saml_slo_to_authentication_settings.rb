# frozen_string_literal: true

# Fase 5: SAML Single Logout (SLO). Mirrors saml_idp_sso_url (fetched from IdP metadata, see
# Pwpush::Identity::SamlMetadataFetcher), but optional: plenty of real IdPs don't advertise a
# SingleLogoutService at all, and SAML login/logout both keep working without one -- see
# AuthenticationSetting#saml_slo_ready?.
class AddSamlSloToAuthenticationSettings < ActiveRecord::Migration[8.1]
  def change
    add_column :authentication_settings, :saml_idp_slo_url, :string
  end
end
