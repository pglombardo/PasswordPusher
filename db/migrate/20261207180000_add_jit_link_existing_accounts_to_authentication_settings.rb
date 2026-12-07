# frozen_string_literal: true

# Fase 4 pentest finding: Pwpush::Identity::JitProvisioner used to always fall back to matching
# an existing local User by email when no ExternalIdentity existed yet for the asserted
# provider+uid -- silently linking a brand new, attacker- or IdP-asserted identity to whatever
# pre-existing local account happens to share that email, with no verification the two actually
# belong to the same person. A compromised directory, a self-editable LDAP `mail` attribute, or a
# misconfigured SAML attribute mapping could use this for account takeover of a pre-existing,
# password-based local account.
#
# Default false (secure by default): JIT provisioning only ever creates a new User or reuses one
# it already linked itself. An admin running a migration from local accounts to LDAP/SAML, who
# wants existing accounts to pick up their SSO identity on first SSO login by email match, must
# explicitly opt in here -- see docs/sso.md.
class AddJitLinkExistingAccountsToAuthenticationSettings < ActiveRecord::Migration[8.1]
  def change
    add_column :authentication_settings, :jit_link_existing_accounts_by_email, :boolean, default: false, null: false
  end
end
