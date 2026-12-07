# frozen_string_literal: true

# Fase 5: Multi-IdP. One row per *additional* SAML IdP configured on top of the original Fase
# 3/4/5 singleton SAML config still on AuthenticationSetting (SPEC-0001's own example: two
# affiliated companies, each with their own SAML IdP, both signing into the same instance). The
# saml_* column names deliberately match AuthenticationSetting's exactly -- see
# Pwpush::Identity::SamlAuthenticator's constructor, which only ever reads
# `setting.saml_sp_entity_id`/`setting.saml_idp_sso_url`/etc. through plain duck typing, so an
# instance of this class is already a drop-in `setting` with zero changes to that class.
class SamlIdentityProvider < ApplicationRecord
  SLUG_FORMAT = /\A[a-z0-9]+(-[a-z0-9]+)*\z/

  validates :name, presence: true
  validates :slug, presence: true, uniqueness: true, format: {with: SLUG_FORMAT}
  validates :saml_idp_metadata_url, :saml_sp_entity_id, presence: true, if: :saml_enabled?
  # saml_idp_sso_url/saml_idp_cert are populated by fetching saml_idp_metadata_url, same as
  # AuthenticationSetting's own SAML fields -- see that model's comment for why they can't be
  # required up front the way the fields above are.

  def saml_ready?
    saml_enabled? && saml_idp_sso_url.present? && saml_idp_cert.present?
  end

  # Fase 5 SLO, same as AuthenticationSetting#saml_slo_ready? -- not every IdP advertises a
  # SingleLogoutService.
  def saml_slo_ready?
    saml_ready? && saml_idp_slo_url.present?
  end
end
