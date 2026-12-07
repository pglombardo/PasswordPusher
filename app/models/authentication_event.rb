# frozen_string_literal: true

# SPEC-0001 §3.5/§4.7: audit trail for identity-federation events. See
# db/migrate/20261207160100_create_authentication_events.rb for why this is not the existing,
# push-scoped AuditLog model.
class AuthenticationEvent < ApplicationRecord
  EVENTS = %w[login_success login_failure jit_provision membership_sync config_change logout logout_response
    scim_provision scim_deprovision].freeze
  # "local" (Fase 4): enforce_sso can block a local-password sign-in before LDAP/SAML is ever
  # involved -- see Users::SessionsController#reject_if_sso_enforced_and_not_owner!. "scim"
  # (Fase 5): Scim::UsersController/Scim::GroupsController, not a login provider at all -- the
  # IdP pushes changes here instead of a user authenticating through it.
  PROVIDERS = %w[ldap saml oidc local scim].freeze

  belongs_to :user, optional: true

  validates :event, presence: true, inclusion: {in: EVENTS}
  validates :provider, inclusion: {in: PROVIDERS}, allow_nil: true
end
