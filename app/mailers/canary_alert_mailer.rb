# frozen_string_literal: true

# One canary trigger can mean one viewer tried the link several times in a row (retries,
# curiosity) -- the SecurityAlert dedup window in AuditLog#check_canary_triggered is intentionally
# none (every trigger alerts), since a canary should never be viewed at all; rate-limiting that
# would defeat the point. Sent to every instance admin/owner.
class CanaryAlertMailer < ApplicationMailer
  def triggered
    @push = params[:push]
    @audit_log = params[:audit_log]
    @subject = _("Canary push triggered: %{name}") % {name: @push.name.presence || @push.url_token}

    recipients = User.where(admin: true).pluck(:email)
    return if recipients.empty?

    mail(to: recipients, subject: @subject)
  end
end
