# frozen_string_literal: true

# SPEC-0001 Fase 5: generic OIDC login, a plain controller -- same "not omniauth" reasoning as
# Users::SamlSessionsController/Users::LdapSessionsController, see
# lib/pwpush/identity/oidc_authenticator.rb.
class Users::OidcSessionsController < Devise::SessionsController
  layout "login"

  prepend_before_action :reject_when_logins_disabled
  prepend_before_action :reject_when_oidc_not_ready
  prepend_before_action :reject_non_html_format

  # GET /users/auth/oidc -- redirects the browser to the OIDC provider's authorization endpoint.
  def new
    setting = AuthenticationSetting.current
    authn_request = Pwpush::Identity::OidcAuthenticator.new(setting).authentication_request_url(callback_url)

    if authn_request
      session[:oidc_state] = authn_request.state
      session[:oidc_nonce] = authn_request.nonce
      redirect_to authn_request.url, allow_other_host: true
    else
      redirect_to new_user_session_path, alert: _("OIDC login is not available right now.")
    end
  end

  # GET /users/auth/oidc/callback
  def create
    setting = AuthenticationSetting.current
    expected_state = session.delete(:oidc_state)
    expected_nonce = session.delete(:oidc_nonce)

    result = Pwpush::Identity::OidcAuthenticator.new(setting).process_callback(
      params[:code], callback_url,
      actual_state: params[:state], expected_state: expected_state, expected_nonce: expected_nonce
    )

    if result.success?
      sign_in_successful_result(result)
    else
      sign_in_failed_result(result)
    end
  end

  private

  def callback_url
    user_oidc_session_callback_url
  end

  def sign_in_successful_result(result)
    provisioned = Pwpush::Identity::JitProvisioner.call(
      provider: "oidc",
      uid: result.uid,
      email: result.email,
      groups: result.groups,
      raw_info: result.raw_info
    )

    AuthenticationEvent.create!(event: "login_success", provider: "oidc", user: provisioned.user, uid: result.uid, ip: request.remote_ip)
    Pwpush::Metrics.increment(:authentication_events, labels: {event: "oidc_login_success", mfa: false})

    sign_in(provisioned.user, event: :authentication)
    redirect_to after_sign_in_path_for(provisioned.user)
  rescue Pwpush::Identity::JitProvisioner::ExistingAccountEmailCollision
    # Same reasoning as Users::LdapSessionsController/Users::SamlSessionsController's identical
    # rescue: logged here, not inside JitProvisioner, since that call's transaction would roll
    # back an AuthenticationEvent written from inside it.
    AuthenticationEvent.create!(
      event: "login_failure", provider: "oidc", uid: result.uid, ip: request.remote_ip,
      user: User.find_by(email: result.email.to_s.downcase),
      detail: "refused to link: #{result.email} already belongs to an existing local account, and " \
        "jit_link_existing_accounts_by_email is off"
    )
    Pwpush::Metrics.increment(:authentication_events, labels: {event: "oidc_login_failure", mfa: false})
    redirect_to new_user_session_path, alert: _("OIDC sign-in failed.")
  end

  # Same reasoning as the other identity controllers: the real error never reaches the end user.
  def sign_in_failed_result(result)
    AuthenticationEvent.create!(event: "login_failure", provider: "oidc", ip: request.remote_ip, detail: result.error)
    Pwpush::Metrics.increment(:authentication_events, labels: {event: "oidc_login_failure", mfa: false})

    redirect_to new_user_session_path, alert: _("OIDC sign-in failed.")
  end

  def reject_when_logins_disabled
    head :not_found if Settings.disable_logins
  end

  def reject_when_oidc_not_ready
    head :not_found unless AuthenticationSetting.current.oidc_ready?
  end

  def reject_non_html_format
    head :not_acceptable unless request.format.html?
  end
end
