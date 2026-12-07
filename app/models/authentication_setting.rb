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
  validate :only_one_record_allowed, on: :create

  # There is only ever one row. Analogous in spirit to Team.default (a well-known singleton
  # lookup), but this one creates itself on first access since, unlike Team, nothing else
  # (a migration) is responsible for seeding it.
  def self.current
    first_or_create!
  end

  private

  def only_one_record_allowed
    errors.add(:base, "only one AuthenticationSetting row is allowed") if AuthenticationSetting.exists?
  end
end
