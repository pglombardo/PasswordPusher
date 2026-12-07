module Admin
  class AuthenticationController < ::AdminController
    # SPEC-0001 §3.3: only the instance owner configures LDAP/SAML (stricter than plain admin?,
    # which the rest of /admin only requires -- see AdminController#require_admin).
    before_action :require_owner

    def edit
      @setting = AuthenticationSetting.current
    end

    def update
      @setting = AuthenticationSetting.current

      if @setting.update(setting_params_keeping_blank_password)
        AuthenticationEvent.create!(
          event: "config_change",
          provider: "ldap",
          user: current_user,
          detail: "Settings updated (ldap_enabled: #{@setting.ldap_enabled?}, saml_enabled: #{@setting.saml_enabled?}, oidc_enabled: #{@setting.oidc_enabled?}, scim_enabled: #{@setting.scim_enabled?})"
        )
        redirect_to edit_admin_authentication_path, notice: _("Authentication settings have been updated.")
      else
        render :edit, status: :unprocessable_entity
      end
    end

    # Tests the already-saved service-account bind, independent of any unsaved form edits -- see
    # app/views/admin/authentication/edit.html.erb for why this is deliberately a separate form
    # from #update rather than testing in-flight (unsaved) values.
    def test_ldap_bind
      result = Pwpush::Identity::LdapAuthenticator.test_connection(AuthenticationSetting.current)

      if result.success?
        redirect_to edit_admin_authentication_path, notice: _("LDAP bind succeeded.")
      else
        # Unlike a failed end-user login (never shown the real reason), this screen is
        # owner-only and exists specifically to diagnose config -- see SPEC-0001 §4.4 point 5.
        redirect_to edit_admin_authentication_path, alert: _("LDAP bind failed: %{error}") % {error: result.error}
      end
    end

    # Fetches saml_idp_metadata_url (the already-saved value, same reasoning as #test_ldap_bind)
    # and stores the parsed SSO URL + certificate -- the one-time, admin-triggered alternative to
    # a periodic refresh job (see the Fase 3 scope note in docs/specs/0001-ldap-saml-sso-rbac.md).
    def fetch_saml_metadata
      setting = AuthenticationSetting.current
      result = Pwpush::Identity::SamlMetadataFetcher.fetch(setting.saml_idp_metadata_url)

      if result.success?
        setting.update!(saml_idp_sso_url: result.sso_url, saml_idp_slo_url: result.slo_url, saml_idp_cert: result.certificate)
        redirect_to edit_admin_authentication_path, notice: _("IdP metadata fetched successfully.")
      else
        redirect_to edit_admin_authentication_path, alert: _("Could not fetch IdP metadata: %{error}") % {error: result.error}
      end
    end

    # Fetches oidc_issuer's `.well-known/openid-configuration` (the already-saved value, same
    # reasoning as #fetch_saml_metadata) and stores the three endpoint URLs it needs.
    def fetch_oidc_discovery
      setting = AuthenticationSetting.current
      result = Pwpush::Identity::OidcDiscoveryFetcher.fetch(setting.oidc_issuer)

      if result.success?
        setting.update!(
          oidc_authorization_endpoint: result.authorization_endpoint,
          oidc_token_endpoint: result.token_endpoint,
          oidc_jwks_uri: result.jwks_uri
        )
        redirect_to edit_admin_authentication_path, notice: _("OIDC discovery document fetched successfully.")
      else
        redirect_to edit_admin_authentication_path, alert: _("Could not fetch OIDC discovery document: %{error}") % {error: result.error}
      end
    end

    # Shows the raw token exactly once -- stored only as digest+hint from here on, same one-time-
    # reveal shape as User#regenerate_authentication_token!. Regenerating invalidates whatever
    # the IdP's SCIM connector was already using, so this is a deliberate, owner-only action, not
    # something #update's generic form save ever does as a side effect.
    def regenerate_scim_bearer_token
      token = AuthenticationSetting.current.regenerate_scim_bearer_token!
      AuthenticationEvent.create!(event: "config_change", provider: "scim", user: current_user, detail: "SCIM bearer token regenerated")
      redirect_to edit_admin_authentication_path, notice: _("New SCIM bearer token: %{token} -- copy it now, it will not be shown again.") % {token: token}
    end

    def revoke_scim_bearer_token
      AuthenticationSetting.current.revoke_scim_bearer_token!
      AuthenticationEvent.create!(event: "config_change", provider: "scim", user: current_user, detail: "SCIM bearer token revoked")
      redirect_to edit_admin_authentication_path, notice: _("SCIM bearer token revoked.")
    end

    private

    def require_owner
      head :forbidden unless current_user.owner?
    end

    def setting_params
      params.require(:authentication_setting).permit(
        :ldap_enabled, :ldap_host, :ldap_port, :ldap_encryption, :ldap_bind_dn, :ldap_bind_password,
        :ldap_base_dn, :ldap_uid_attribute, :ldap_email_attribute, :ldap_group_attribute, :ldap_group_base_dn,
        :saml_enabled, :saml_idp_metadata_url, :saml_sp_entity_id,
        :saml_attribute_email, :saml_attribute_name, :saml_attribute_groups,
        :oidc_enabled, :oidc_issuer, :oidc_client_id, :oidc_client_secret,
        :oidc_attribute_email, :oidc_attribute_groups,
        :scim_enabled,
        :enforce_sso, :jit_link_existing_accounts_by_email
      )
    end

    # A blank bind_password/client_secret in the submitted form means "leave it as-is", not
    # "clear it" -- neither field is ever pre-filled with the real (decrypted) secret for an
    # existing setting.
    def setting_params_keeping_blank_password
      attrs = setting_params
      attrs = attrs.except(:ldap_bind_password) if attrs[:ldap_bind_password].blank?
      attrs = attrs.except(:oidc_client_secret) if attrs[:oidc_client_secret].blank?
      attrs
    end
  end
end
