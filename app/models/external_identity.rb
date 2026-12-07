# frozen_string_literal: true

# Links a User to the identity provider record that authenticated them (Fase 2 LDAP / Fase 3
# SAML JIT provisioning). Not yet written to anywhere as of Fase 1 -- this is schema foundation.
class ExternalIdentity < ApplicationRecord
  PROVIDERS = %w[ldap saml oidc].freeze

  belongs_to :user

  validates :provider, presence: true, inclusion: {in: PROVIDERS}
  validates :uid, presence: true, uniqueness: {scope: :provider}
end
