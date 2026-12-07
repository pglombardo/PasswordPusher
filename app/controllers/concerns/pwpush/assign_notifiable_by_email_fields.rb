# frozen_string_literal: true

module Pwpush
  module AssignNotifiableByEmailFields
    extend ActiveSupport::Concern

    # Encrypted attributes keep their stored value when the key is omitted.
    # Always assign so a missing param clears the previous recipients.
    def assign_notify_by_email_fields(record, notify_emails_params)
      record.notify_emails_to = notify_emails_params[:notify_emails_to]
      record.notify_emails_to_locale = notify_emails_params[:notify_emails_to_locale]
    end
  end
end
