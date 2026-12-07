# frozen_string_literal: true

# SPEC-0001 §4.6: the single row of LDAP/SAML config, edited via /admin/authentication.
# Deliberately DB-backed (not Settings/PWP__*) so an operator without deploy access can configure
# it themselves; see config/initializers/active_record_encryption.rb for how ldap_bind_password
# is encrypted at rest.
class AuthenticationSetting < ApplicationRecord
  ENCRYPTIONS = %w[plain simple_tls starttls].freeze

  encrypts :ldap_bind_password
  encrypts :oidc_client_secret

  validates :ldap_encryption, inclusion: {in: ENCRYPTIONS}
  validates :ldap_host, :ldap_base_dn, :ldap_bind_dn, :ldap_bind_password, :ldap_uid_attribute,
    :ldap_email_attribute, presence: true, if: :ldap_enabled?

  validates :saml_idp_metadata_url, :saml_sp_entity_id, presence: true, if: :saml_enabled?
  # saml_idp_sso_url/saml_idp_cert are populated by fetching saml_idp_metadata_url (see
  # Pwpush::Identity::SamlMetadataFetcher), not typed in directly -- so they can't be required
  # up front the way the other SAML fields are: enabling SAML before ever fetching metadata is a
  # normal, if incomplete, intermediate state, not an invalid one.

  validates :oidc_issuer, :oidc_client_id, :oidc_client_secret, presence: true, if: :oidc_enabled?
  # oidc_authorization_endpoint/oidc_token_endpoint/oidc_jwks_uri are populated by fetching
  # oidc_issuer's discovery document (Pwpush::Identity::OidcDiscoveryFetcher), same reasoning as
  # the SAML fields above.

  validate :only_one_record_allowed, on: :create

  # There is only ever one row. Analogous in spirit to Team.default (a well-known singleton
  # lookup), but this one creates itself on first access since, unlike Team, nothing else
  # (a migration) is responsible for seeding it.
  def self.current
    first_or_create!
  end

  # saml_enabled? alone isn't enough to actually attempt a login: the admin also needs to have
  # fetched IdP metadata at least once (see Pwpush::Identity::SamlMetadataFetcher) so
  # saml_idp_sso_url/saml_idp_cert are populated.
  def saml_ready?
    saml_enabled? && saml_idp_sso_url.present? && saml_idp_cert.present?
  end

  # Fase 5: SLO is optional on top of saml_ready? -- not every IdP advertises a
  # SingleLogoutService (Pwpush::Identity::SamlMetadataFetcher#parse leaves saml_idp_slo_url nil
  # when it's absent), and SAML login/logout both work fine without one: signing out just skips
  # the IdP-side round trip and clears the local session only.
  def saml_slo_ready?
    saml_ready? && saml_idp_slo_url.present?
  end

  # Fase 5: generic OIDC. oidc_enabled? alone isn't enough either, same reasoning as saml_ready?
  # -- the admin also needs to have fetched the issuer's discovery document at least once (see
  # Pwpush::Identity::OidcDiscoveryFetcher) so the three endpoint columns are populated.
  def oidc_ready?
    oidc_enabled? && oidc_client_id.present? && oidc_client_secret.present? &&
      oidc_authorization_endpoint.present? && oidc_token_endpoint.present? && oidc_jwks_uri.present?
  end

  # Fase 5: SCIM provisioning. scim_enabled? alone isn't enough -- a bearer token has to actually
  # exist (see #regenerate_scim_bearer_token!) for Scim::BaseController to authenticate anything
  # against.
  def scim_ready?
    scim_enabled? && scim_bearer_token_digest.present?
  end

  def scim_bearer_token_masked
    return nil if scim_bearer_token_hint.blank?

    Pwpush::AuthenticationTokenDigest.masked(scim_bearer_token_hint)
  end

  # Returns the new raw token -- the only time it's ever available outside the IdP's own SCIM
  # connector config, same one-time-reveal shape as User#regenerate_authentication_token!. The
  # digest/hint storage is the exact same Pwpush::AuthenticationTokenDigest helper that backs
  # that token, not a reimplementation.
  def regenerate_scim_bearer_token!
    token = Devise.friendly_token(32)
    update!(scim_bearer_token_digest: Pwpush::AuthenticationTokenDigest.hexdigest(token), scim_bearer_token_hint: Pwpush::AuthenticationTokenDigest.hint_for(token))
    token
  end

  def revoke_scim_bearer_token!
    update!(scim_bearer_token_digest: nil, scim_bearer_token_hint: nil)
  end

  # Constant-time compare against the stored digest, same reasoning as
  # Pwpush::TokenAuthentication::ClassMethods#secure_authentication_token_digest? -- a SCIM bearer
  # token is exactly as sensitive as a user's own API token.
  def scim_bearer_token_valid?(presented_token)
    return false if presented_token.blank? || scim_bearer_token_digest.blank?

    presented_digest = Pwpush::AuthenticationTokenDigest.hexdigest(presented_token)
    return false if presented_digest.blank? || presented_digest.bytesize != scim_bearer_token_digest.bytesize

    ActiveSupport::SecurityUtils.secure_compare(scim_bearer_token_digest, presented_digest)
  end

  private

  def only_one_record_allowed
    errors.add(:base, "only one AuthenticationSetting row is allowed") if AuthenticationSetting.exists?
  end
end
