# frozen_string_literal: true

# TeamPushPolicy#rotation_reminder_days -- one nudge, sent once (RotationReminderJob sets
# Push#rotation_reminder_sent_at right after), reminding the creator that a shared credential
# tends to go stale and should be rotated. Never resends, and never reminds about an expired push
# (rotating something already deleted has no value).
class RotationReminderMailer < ApplicationMailer
  def remind
    @push = params[:push]
    @subject = _("Reminder: consider rotating the credential in \"%{name}\"") % {name: @push.name.presence || @push.url_token}

    return if @push.user&.email.blank?

    mail(to: @push.user.email, subject: @subject)
  end
end
