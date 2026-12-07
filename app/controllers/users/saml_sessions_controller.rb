# frozen_string_literal: true

# SPEC-0001 §4.5: SAML login, a plain controller (same reasoning as Users::LdapSessionsController)
# rather than going through omniauth-saml/Devise's :omniauthable -- see
# lib/pwpush/identity/saml_authenticator.rb for why.
class Users::SamlSessionsController < Devise::SessionsController
  layout "login"

  # Scoped to new/create only: disable_logins blocks starting a NEW SAML session, not finishing
  # a logout already in flight (slo_callback) -- a disabled-logins instance must still let an
  # SLO round trip complete, SP- or IdP-initiated, rather than leaving the browser stuck.
  prepend_before_action :reject_when_logins_disabled, only: [:new, :create]
  prepend_before_action :reject_when_saml_not_ready
  prepend_before_action :reject_non_html_format, only: [:new]

  # The IdP's POST to our ACS/SLO endpoints carries no Rails CSRF token by design -- SAMLResponse's
  # own signature is the security boundary here, same as any SAML/OmniAuth callback endpoint.
  skip_before_action :verify_authenticity_token, only: [:create, :slo_callback], raise: false

  # GET /users/auth/saml -- redirects the browser to the IdP to start SP-initiated login.
  def new
    setting = AuthenticationSetting.current
    authn_request = Pwpush::Identity::SamlAuthenticator.new(setting).authentication_request_url(callback_url)

    if authn_request
      # Fase 4 pentest hardening: stashed here, checked in #create -- see
      # SamlAuthenticator#process_response's expected_request_id comment for why.
      session[:saml_request_id] = authn_request.uuid
      redirect_to authn_request.url, allow_other_host: true
    else
      redirect_to new_user_session_path, alert: _("SAML login is not available right now.")
    end
  end

  # POST /users/auth/saml/callback
  def create
    setting = AuthenticationSetting.current
    expected_request_id = session.delete(:saml_request_id)
    result = Pwpush::Identity::SamlAuthenticator.new(setting).process_response(
      params[:SAMLResponse], callback_url, expected_request_id: expected_request_id
    )

    if result.success?
      sign_in_successful_result(result)
    else
      sign_in_failed_result(result)
    end
  end

  # GET/POST /users/auth/saml/slo/callback -- the IdP is only ever given this one SLO endpoint,
  # for both directions: its own reply to the LogoutRequest Users::SessionsController#destroy
  # sent, and an unsolicited LogoutRequest it initiates itself (e.g. the user signing out of
  # another SP sharing this IdP, or an admin forcing a logout at the IdP). Which one applies is
  # decided by which SAML* param is present, same as every real IdP's own SLO endpoint does it --
  # see SamlAuthenticator#process_logout_response/#process_logout_request for the two different
  # ruby-saml parser classes this maps to.
  def slo_callback
    setting = AuthenticationSetting.current
    authenticator = Pwpush::Identity::SamlAuthenticator.new(setting)

    if params[:SAMLResponse].present?
      expected_request_id = session.delete(:saml_logout_request_id)
      result = authenticator.process_logout_response(params[:SAMLResponse], slo_callback_url, expected_request_id: expected_request_id)
      AuthenticationEvent.create!(event: "logout_response", provider: "saml", ip: request.remote_ip, detail: result.error) unless result.success?
    elsif params[:SAMLRequest].present?
      result = authenticator.process_logout_request(params[:SAMLRequest], slo_callback_url)

      if result.success?
        # Front-channel SLO: the browser making this request IS the one holding our own session
        # cookie, if any -- signed out here regardless of whether result.name_id matches the
        # signed-in user exactly. The cookie is the actual thing being terminated; refusing to
        # clear it over a NameID mismatch would leave a session the IdP now believes is gone.
        sign_out(current_user) if current_user
        AuthenticationEvent.create!(event: "logout", provider: "saml", ip: request.remote_ip, detail: "IdP-initiated (NameID: #{result.name_id})")
        return redirect_to result.response_url, allow_other_host: true
      else
        AuthenticationEvent.create!(event: "logout_response", provider: "saml", ip: request.remote_ip, detail: result.error)
      end
    end

    redirect_to after_sign_out_path_for(:user)
  end

  private

  def callback_url
    user_saml_session_callback_url
  end

  def slo_callback_url
    user_saml_slo_callback_url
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
  rescue Pwpush::Identity::JitProvisioner::ExistingAccountEmailCollision
    # Logged here, not inside JitProvisioner: that call runs in a transaction, which a raise
    # from inside it rolls back -- an AuthenticationEvent written there would vanish with it.
    # Same "don't tell the browser why" rule as #sign_in_failed_result below.
    AuthenticationEvent.create!(
      event: "login_failure", provider: "saml", uid: result.uid, ip: request.remote_ip,
      user: User.find_by(email: result.email.to_s.downcase),
      detail: "refused to link: #{result.email} already belongs to an existing local account, and " \
        "jit_link_existing_accounts_by_email is off"
    )
    Pwpush::Metrics.increment(:authentication_events, labels: {event: "saml_login_failure", mfa: false})
    redirect_to new_user_session_path, alert: _("SAML sign-in failed.")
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
