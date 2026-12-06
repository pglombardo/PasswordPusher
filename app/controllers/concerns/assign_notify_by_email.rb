# frozen_string_literal: true

module AssignNotifyByEmail
  extend ActiveSupport::Concern

  # Encrypted attributes keep their stored value when the key is omitted.
  # Always assign so a missing param clears the previous recipients.
  def assign_notify_by_email_fields(push, notify_emails_params)
    push.notify_emails_to = notify_emails_params[:notify_emails_to]
    push.notify_emails_to_locale = notify_emails_params[:notify_emails_to_locale]
  end
end
