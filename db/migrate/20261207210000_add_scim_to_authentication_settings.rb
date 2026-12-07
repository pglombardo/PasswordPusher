# frozen_string_literal: true

# Fase 5: SCIM provisioning. One bearer token for the whole instance -- same singleton-row shape
# as every other provider config on this table -- which the IdP's SCIM connector authenticates
# with against /scim/v2/*. Digest/hint storage mirrors Pwpush::TokenAuthentication (User's own
# API token): the raw token is shown to the admin exactly once, right after it's (re)generated,
# and never recoverable from the database afterward.
class AddScimToAuthenticationSettings < ActiveRecord::Migration[8.1]
  def change
    add_column :authentication_settings, :scim_enabled, :boolean, default: false, null: false
    add_column :authentication_settings, :scim_bearer_token_digest, :string, limit: 64
    add_column :authentication_settings, :scim_bearer_token_hint, :string, limit: 4
  end
end
