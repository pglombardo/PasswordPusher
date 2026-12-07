# frozen_string_literal: true

class Users::SessionsController < Devise::SessionsController
  include Devise::Controllers::Rememberable

  # Same budget as the per-account password throttle (Rack::Attack "logins/email").
  OTP_ATTEMPT_LIMIT = 5
  OTP_ATTEMPT_WINDOW = 20.seconds

  layout "login"

  # Prepend so this runs before Devise::SessionsController#create (warden.authenticate! would
  # otherwise sign in with password only and bypass the OTP step).
  # Register the format reject last so it runs first (prepended callbacks run in reverse order).
  # Sign-out is omitted: the header logout form is a Turbo submission, whose
  # format is turbo_stream rather than html.
  prepend_before_action :authenticate_with_two_factor, only: [:create]
  prepend_before_action :reject_when_logins_disabled, only: [:new, :create]
  prepend_before_action :reject_non_html_format, only: [:new, :create]

  # before_action :configure_sign_in_params, only: [:create]

  # GET /resource/sign_in
  # def new
  #   super
  # end

  # POST /resource/sign_in
  # def create
  #   super
  # end

  # DELETE /resource/sign_out
  #
  # Fase 5: SAML Single Logout (SLO). A user who signed in via SAML, with SLO configured (see
  # AuthenticationSetting#saml_slo_ready?), is redirected to the IdP to end its session too,
  # instead of the plain local-only sign-out every other user gets. The local session is cleared
  # here regardless -- same reasoning as Users::SamlSessionsController#logout_request_url's
  # comment: the user is leaving the app either way, so there's no reason to wait on the IdP's
  # own round trip before doing that part.
  def destroy
    user = current_user
    setting = AuthenticationSetting.current
    saml_identity = user&.external_identities&.find_by(provider: "saml")

    logout_request = saml_identity && setting.saml_slo_ready? &&
      Pwpush::Identity::SamlAuthenticator.new(setting).logout_request_url(saml_identity.uid, user_saml_slo_callback_url)

    return super unless logout_request

    sign_out(resource_name)
    session[:saml_logout_request_id] = logout_request.uuid
    AuthenticationEvent.create!(event: "logout", provider: "saml", user: user, ip: request.remote_ip)
    redirect_to logout_request.url, allow_other_host: true, status: :see_other
  end

  def authenticate_with_two_factor
    if sign_in_params[:email].present?
      self.resource = resource_class.find_for_database_authentication(
        email: sign_in_params[:email]
      )
      clear_otp_user_from_session
      return if reject_if_sso_enforced_and_not_owner!(resource)

      start_two_factor_if_required if resource&.otp_required_for_login?
    elsif session[:otp_user_id].present?
      complete_two_factor_sign_in
    end
  end

  # SPEC-0001 §3.1/§4.7 (Fase 4): enforce_sso never blocks 100% of local login -- the owner
  # always has this "break-glass" path, so a dead IdP can never cause a full instance lockout.
  # Blocks local login outright -- before any password check -- for every account except the
  # instance owner, once an admin has turned enforce_sso on. Checking this before the password
  # (rather than signing in and then kicking the user back out) means a blocked account's
  # password is never even compared, and the OTP step is never reached either.
  def reject_if_sso_enforced_and_not_owner!(user)
    return false if user.nil? # unknown email: let the normal "invalid credentials" flow handle it
    return false unless AuthenticationSetting.current.enforce_sso?
    return false if user.owner?

    AuthenticationEvent.create!(
      event: "login_failure", provider: "local", user: user, ip: request.remote_ip,
      detail: "blocked: enforce_sso is on and this account is not the instance owner"
    )
    Pwpush::Metrics.increment(:authentication_events, labels: {event: "local_login_blocked_by_enforce_sso", mfa: false})

    redirect_to new_user_session_path, alert: _("Local sign-in is disabled. Please use your organization's single sign-on.")
    true
  end

  def start_two_factor_if_required
    return unless resource.valid_password?(sign_in_params[:password])

    session[:remember_me] = Devise::TRUE_VALUES.include?(sign_in_params[:remember_me])
    session[:otp_user_id] = resource.id
    render :otp, status: :unprocessable_content
  end

  def complete_two_factor_sign_in
    self.resource = resource_class.find_by(id: session[:otp_user_id])
    unless resource
      clear_otp_user_from_session
      redirect_to new_user_session_path, alert: _("Session expired. Please sign in again.")
      return
    end

    # Checked before verify so a guess over the limit is not tested against the code.
    # The counter lives in the cache, keyed only by user id, so a new source address
    # or another password submission does not grant a fresh budget.
    if otp_attempt_limit_exceeded?(resource)
      Pwpush::Metrics.increment(
        :authentication_events,
        labels: {event: "mfa_rate_limited", mfa: true}
      )
      head :too_many_requests
      return
    end

    if resource.verify_and_consume_otp!(params[:otp_attempt])
      want_remember_me = session.delete(:remember_me)
      clear_otp_user_from_session
      remember_me(resource) if want_remember_me
      set_flash_message!(:notice, :signed_in)
      sign_in(resource, event: :authentication)
      respond_with resource, location: after_sign_in_path_for(resource)
    else
      Pwpush::Metrics.increment(
        :authentication_events,
        labels: {event: "mfa_failure", mfa: true}
      )
      flash.now[:alert] = _("Incorrect verification code.")
      render :otp, status: :unprocessable_content
    end
  end

  def clear_otp_user_from_session
    session.delete(:otp_user_id)
    session.delete(:remember_me)
  end

  # after_sign_out_path_for
  #
  # This method is called after the user has signed out.
  # Ensure the session data is cleared and the session cookie is deleted.
  #
  def reject_when_logins_disabled
    return unless Settings.disable_logins

    head :not_found
  end

  # Format suffixes are not routed. This rejects Accept: application/json (and
  # other non-HTML formats) on the unsuffixed path before password or OTP checks.
  def reject_non_html_format
    head :not_acceptable unless request.format.html?
  end

  def after_sign_out_path_for(resource_or_scope)
    reset_session  # Explicitly clear the session data
    cookies.delete("_PasswordPusher_session") # Delete the session cookie
    root_path      # Redirect to the root path after logout
  end

  private

  def otp_attempt_limit_exceeded?(user)
    count = Rails.cache.increment(
      "otp-sign-in:#{user.id}",
      1,
      expires_in: OTP_ATTEMPT_WINDOW
    )
    count.present? && count > OTP_ATTEMPT_LIMIT
  end

  # protected

  # If you have extra params to permit, append them to the sanitizer.
  # def configure_sign_in_params
  #   devise_parameter_sanitizer.permit(:sign_in, keys: [:attribute])
  # end
end
