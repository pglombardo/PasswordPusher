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
          detail: "LDAP settings updated (ldap_enabled: #{@setting.ldap_enabled?})"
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

    private

    def require_owner
      head :forbidden unless current_user.owner?
    end

    def setting_params
      params.require(:authentication_setting).permit(
        :ldap_enabled, :ldap_host, :ldap_port, :ldap_encryption, :ldap_bind_dn, :ldap_bind_password,
        :ldap_base_dn, :ldap_uid_attribute, :ldap_email_attribute, :ldap_group_attribute, :ldap_group_base_dn,
        :enforce_sso
      )
    end

    # A blank bind_password in the submitted form means "leave it as-is", not "clear it" -- the
    # field is never pre-filled with the real (decrypted) secret for an existing setting.
    def setting_params_keeping_blank_password
      attrs = setting_params
      attrs = attrs.except(:ldap_bind_password) if attrs[:ldap_bind_password].blank?
      attrs
    end
  end
end
