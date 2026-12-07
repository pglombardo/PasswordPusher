# frozen_string_literal: true

# SPEC-0001 §4.5: SAML login, a plain controller (same reasoning as Users::LdapSessionsController)
# rather than going through omniauth-saml/Devise's :omniauthable -- see
# lib/pwpush/identity/saml_authenticator.rb for why.
class Users::SamlSessionsController < Devise::SessionsController
  layout "login"

  prepend_before_action :reject_when_logins_disabled
  prepend_before_action :reject_when_saml_not_ready
  prepend_before_action :reject_non_html_format, only: [:new]

  # The IdP's POST to our ACS endpoint carries no Rails CSRF token by design -- SAMLResponse's own
  # signature is the security boundary here, same as any SAML/OmniAuth callback endpoint.
  skip_before_action :verify_authenticity_token, only: [:create], raise: false

  # GET /users/auth/saml -- redirects the browser to the IdP to start SP-initiated login.
  def new
    setting = AuthenticationSetting.current
    redirect_url = Pwpush::Identity::SamlAuthenticator.new(setting).authentication_request_url(callback_url)

    if redirect_url
      redirect_to redirect_url, allow_other_host: true
    else
      redirect_to new_user_session_path, alert: _("SAML login is not available right now.")
    end
  end

  # POST /users/auth/saml/callback
  def create
    setting = AuthenticationSetting.current
    result = Pwpush::Identity::SamlAuthenticator.new(setting).process_response(params[:SAMLResponse], callback_url)

    if result.success?
      sign_in_successful_result(result)
    else
      sign_in_failed_result(result)
    end
  end

  private

  def callback_url
    user_saml_session_callback_url
  end

  def sign_in_successful_result(result)
    provisioned = Pwpush::Identity::JitProvisioner.call(
      provider: "saml",
      uid: result.uid,
      email: result.email,
      groups: result.groups,
      raw_info: result.raw_info
    )

    AuthenticationEvent.create!(event: "login_success", provider: "saml", user: provisioned.user, uid: result.uid, ip: request.remote_ip)
    Pwpush::Metrics.increment(:authentication_events, labels: {event: "saml_login_success", mfa: false})

    sign_in(provisioned.user, event: :authentication)
    redirect_to after_sign_in_path_for(provisioned.user)
  end

  # Same reasoning as Users::LdapSessionsController: the real error never reaches the end user.
  def sign_in_failed_result(result)
    AuthenticationEvent.create!(event: "login_failure", provider: "saml", ip: request.remote_ip, detail: result.error)
    Pwpush::Metrics.increment(:authentication_events, labels: {event: "saml_login_failure", mfa: false})

    redirect_to new_user_session_path, alert: _("SAML sign-in failed.")
  end

  def reject_when_logins_disabled
    head :not_found if Settings.disable_logins
  end

  def reject_when_saml_not_ready
    head :not_found unless AuthenticationSetting.current.saml_ready?
  end

  def reject_non_html_format
    head :not_acceptable unless request.format.html?
  end
end
