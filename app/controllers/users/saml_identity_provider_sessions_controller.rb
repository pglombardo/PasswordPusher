# frozen_string_literal: true

# Fase 5: Multi-IdP -- the same SAML login/SLO flow as Users::SamlSessionsController, just keyed
# by SamlIdentityProvider#slug instead of the AuthenticationSetting singleton. Deliberately a
# separate controller rather than a `:slug` param grafted onto that one: this login flow already
# got a real pentest pass (Fase 4) and real protocol-round-trip validation against signed
# fixtures (Fase 3), and duplicating ~90 lines here is a lot cheaper than risking either of those
# by threading an optional provider lookup through code that's already correct and already
# proven. Pwpush::Identity::SamlAuthenticator itself needs zero changes either way -- it already
# takes its settings object as a plain duck-typed argument.
class Users::SamlIdentityProviderSessionsController < Devise::SessionsController
  layout "login"

  prepend_before_action :reject_when_logins_disabled, only: [:new, :create]
  prepend_before_action :load_identity_provider
  prepend_before_action :reject_non_html_format, only: [:new]

  skip_before_action :verify_authenticity_token, only: [:create, :slo_callback], raise: false

  # GET /users/auth/saml/providers/:slug
  def new
    authn_request = Pwpush::Identity::SamlAuthenticator.new(@idp).authentication_request_url(callback_url)

    if authn_request
      session[request_id_session_key] = authn_request.uuid
      redirect_to authn_request.url, allow_other_host: true
    else
      redirect_to new_user_session_path, alert: _("SAML login is not available right now.")
    end
  end

  # POST /users/auth/saml/providers/:slug/callback
  def create
    expected_request_id = session.delete(request_id_session_key)
    result = Pwpush::Identity::SamlAuthenticator.new(@idp).process_response(
      params[:SAMLResponse], callback_url, expected_request_id: expected_request_id
    )

    if result.success?
      sign_in_successful_result(result)
    else
      sign_in_failed_result(result)
    end
  end

  # GET/POST /users/auth/saml/providers/:slug/slo/callback -- same two-direction handling as
  # Users::SamlSessionsController#slo_callback.
  def slo_callback
    authenticator = Pwpush::Identity::SamlAuthenticator.new(@idp)

    if params[:SAMLResponse].present?
      expected_request_id = session.delete(logout_request_id_session_key)
      result = authenticator.process_logout_response(params[:SAMLResponse], slo_callback_url, expected_request_id: expected_request_id)
      AuthenticationEvent.create!(event: "logout_response", provider: "saml", ip: request.remote_ip, detail: "Multi-IdP #{@idp.slug}: #{result.error}") unless result.success?
    elsif params[:SAMLRequest].present?
      result = authenticator.process_logout_request(params[:SAMLRequest], slo_callback_url)

      if result.success?
        sign_out(current_user) if current_user
        AuthenticationEvent.create!(event: "logout", provider: "saml", ip: request.remote_ip, detail: "Multi-IdP #{@idp.slug}, IdP-initiated (NameID: #{result.name_id})")
        return redirect_to result.response_url, allow_other_host: true
      else
        AuthenticationEvent.create!(event: "logout_response", provider: "saml", ip: request.remote_ip, detail: "Multi-IdP #{@idp.slug}: #{result.error}")
      end
    end

    redirect_to after_sign_out_path_for(:user)
  end

  private

  def load_identity_provider
    @idp = SamlIdentityProvider.find_by(slug: params[:slug])
    head :not_found unless @idp&.saml_ready?
  end

  def request_id_session_key
    "saml_request_id:#{params[:slug]}"
  end

  def logout_request_id_session_key
    "saml_logout_request_id:#{params[:slug]}"
  end

  def callback_url
    user_saml_provider_session_callback_url(slug: @idp.slug)
  end

  def slo_callback_url
    user_saml_provider_slo_callback_url(slug: @idp.slug)
  end

  def sign_in_successful_result(result)
    provisioned = Pwpush::Identity::JitProvisioner.call(
      provider: "saml", provider_key: @idp.slug,
      uid: result.uid, email: result.email, groups: result.groups, raw_info: result.raw_info
    )

    AuthenticationEvent.create!(event: "login_success", provider: "saml", user: provisioned.user, uid: result.uid, ip: request.remote_ip, detail: "Multi-IdP: #{@idp.slug}")
    Pwpush::Metrics.increment(:authentication_events, labels: {event: "saml_login_success", mfa: false})

    sign_in(provisioned.user, event: :authentication)
    redirect_to after_sign_in_path_for(provisioned.user)
  rescue Pwpush::Identity::JitProvisioner::ExistingAccountEmailCollision
    AuthenticationEvent.create!(
      event: "login_failure", provider: "saml", uid: result.uid, ip: request.remote_ip,
      user: User.find_by(email: result.email.to_s.downcase),
      detail: "Multi-IdP #{@idp.slug}: refused to link: #{result.email} already belongs to an existing local account, and " \
        "jit_link_existing_accounts_by_email is off"
    )
    Pwpush::Metrics.increment(:authentication_events, labels: {event: "saml_login_failure", mfa: false})
    redirect_to new_user_session_path, alert: _("SAML sign-in failed.")
  end

  def sign_in_failed_result(result)
    AuthenticationEvent.create!(event: "login_failure", provider: "saml", ip: request.remote_ip, detail: "Multi-IdP #{@idp.slug}: #{result.error}")
    Pwpush::Metrics.increment(:authentication_events, labels: {event: "saml_login_failure", mfa: false})

    redirect_to new_user_session_path, alert: _("SAML sign-in failed.")
  end

  def reject_when_logins_disabled
    head :not_found if Settings.disable_logins
  end

  def reject_non_html_format
    head :not_acceptable unless request.format.html?
  end
end
