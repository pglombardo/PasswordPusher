# frozen_string_literal: true

# SPEC-0001 §4.4: LDAP login. Subclasses Devise::SessionsController (like
# Users::SessionsController) purely to get #sign_in and #after_sign_in_path_for for free; LDAP
# itself has nothing to do with Devise's own authenticatable modules.
class Users::LdapSessionsController < Devise::SessionsController
  layout "login"

  prepend_before_action :reject_when_logins_disabled
  prepend_before_action :reject_when_ldap_disabled
  prepend_before_action :reject_non_html_format

  def create
    result = Pwpush::Identity::LdapAuthenticator.new(AuthenticationSetting.current).authenticate(
      username: params[:username].to_s,
      password: params[:password].to_s
    )

    if result.success?
      sign_in_successful_result(result)
    else
      sign_in_failed_result(result)
    end
  end

  private

  def sign_in_successful_result(result)
    provisioned = Pwpush::Identity::JitProvisioner.call(
      provider: "ldap",
      uid: result.uid,
      email: result.email,
      groups: result.groups,
      raw_info: result.raw_info
    )

    AuthenticationEvent.create!(event: "login_success", provider: "ldap", user: provisioned.user, uid: result.uid, ip: request.remote_ip)
    Pwpush::Metrics.increment(:authentication_events, labels: {event: "ldap_login_success", mfa: false})

    sign_in(provisioned.user, event: :authentication)
    redirect_to after_sign_in_path_for(provisioned.user)
  rescue Pwpush::Identity::JitProvisioner::ExistingAccountEmailCollision
    # Logged here, not inside JitProvisioner: that call runs in a transaction, which a raise
    # from inside it rolls back -- an AuthenticationEvent written there would vanish with it.
    # Same "don't tell the browser why" rule as #sign_in_failed_result below.
    AuthenticationEvent.create!(
      event: "login_failure", provider: "ldap", uid: result.uid, ip: request.remote_ip,
      user: User.find_by(email: result.email.to_s.downcase),
      detail: "refused to link: #{result.email} already belongs to an existing local account, and " \
        "jit_link_existing_accounts_by_email is off"
    )
    Pwpush::Metrics.increment(:authentication_events, labels: {event: "ldap_login_failure", mfa: false})
    redirect_to new_user_session_path, alert: _("Invalid username or password.")
  end

  # The real error (result.error) is never shown to the end user -- it can reveal whether a
  # username exists in the directory, or leak directory internals. It's logged to
  # AuthenticationEvent#detail for an owner to read, per SPEC-0001 §4.4 point 5.
  def sign_in_failed_result(result)
    AuthenticationEvent.create!(event: "login_failure", provider: "ldap", uid: params[:username].to_s, ip: request.remote_ip, detail: result.error)
    Pwpush::Metrics.increment(:authentication_events, labels: {event: "ldap_login_failure", mfa: false})

    redirect_to new_user_session_path, alert: _("Invalid username or password.")
  end

  def reject_when_logins_disabled
    head :not_found if Settings.disable_logins
  end

  def reject_when_ldap_disabled
    head :not_found unless AuthenticationSetting.current.ldap_enabled?
  end

  def reject_non_html_format
    head :not_acceptable unless request.format.html?
  end
end
