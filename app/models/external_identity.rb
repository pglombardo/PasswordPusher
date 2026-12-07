# frozen_string_literal: true

# Links a User to the identity provider record that authenticated them (Fase 2 LDAP / Fase 3
# SAML JIT provisioning). Not yet written to anywhere as of Fase 1 -- this is schema foundation.
class ExternalIdentity < ApplicationRecord
  PROVIDERS = %w[ldap saml oidc].freeze

  belongs_to :user

  validates :provider, presence: true, inclusion: {in: PROVIDERS}
  # provider_key defaults to "" for every singleton LDAP/SAML/OIDC identity (the only kind before
  # Fase 5 Multi-IdP) and holds a SamlIdentityProvider#slug for a Multi-IdP SAML login -- see
  # db/migrate/20261207220100_add_provider_key_to_external_identities.rb for why a SAML NameID
  # needs this scope at all (it's only unique within its own IdP, not globally) and why the
  # default is "" rather than nil.
  validates :uid, presence: true, uniqueness: {scope: [:provider, :provider_key]}
end
