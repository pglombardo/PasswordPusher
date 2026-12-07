# frozen_string_literal: true

# SPEC-0001 §4.6: the single row of LDAP/SAML config, edited via /admin/authentication.
# Deliberately DB-backed (not Settings/PWP__*) so an operator without deploy access can configure
# it themselves; see config/initializers/active_record_encryption.rb for how ldap_bind_password
# is encrypted at rest.
class AuthenticationSetting < ApplicationRecord
  ENCRYPTIONS = %w[plain simple_tls starttls].freeze

  encrypts :ldap_bind_password

  validates :ldap_encryption, inclusion: {in: ENCRYPTIONS}
  validates :ldap_host, :ldap_base_dn, :ldap_bind_dn, :ldap_bind_password, :ldap_uid_attribute,
    :ldap_email_attribute, presence: true, if: :ldap_enabled?

  validates :saml_idp_metadata_url, :saml_sp_entity_id, presence: true, if: :saml_enabled?
  # saml_idp_sso_url/saml_idp_cert are populated by fetching saml_idp_metadata_url (see
  # Pwpush::Identity::SamlMetadataFetcher), not typed in directly -- so they can't be required
  # up front the way the other SAML fields are: enabling SAML before ever fetching metadata is a
  # normal, if incomplete, intermediate state, not an invalid one.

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

  private

  def only_one_record_allowed
    errors.add(:base, "only one AuthenticationSetting row is allowed") if AuthenticationSetting.exists?
  end
end
