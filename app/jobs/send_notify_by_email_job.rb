# frozen_string_literal: true

class SendNotifyByEmailJob < ApplicationJob
  queue_as :default

  retry_on Net::SMTPServerBusy, Net::OpenTimeout, Timeout::Error, Errno::ECONNRESET,
    wait: :polynomially_longer, attempts: 3

  def perform(notify_by_email_id)
    notify_by_email = NotifyByEmail.find_by(id: notify_by_email_id)

    if notify_by_email.nil?
      Rails.logger.error "[SendNotifyByEmailJob] NotifyByEmail not found: #{notify_by_email_id}"

      return
    end

    push = notify_by_email.assign_fields_to_push

    unless push.valid_notify_by_email?
      notify_by_email.update(status: :failed, error_message: push.errors.full_messages.join(". ") + ".", proceed_at: Time.current)

      return
    end

    return unless notify_by_email.pending?

    successful_sends = []

    begin
      notify_by_email.processing!

      locale = notify_by_email.locale
      recipients = push.class.sanitize_notify_emails(notify_by_email.recipients)

      recipients.each do |recipient|
        mail = PushCreatedMailer.with(push: push, recipient: recipient, locale: locale).notify
        mail.deliver_now
        successful_sends << recipient
      rescue => e
        Rails.logger.error "[SendNotifyByEmailJob] Error sending email (#{e.class}): #{e.message} (#{e.backtrace&.first})"
      end

      status, error_message = if successful_sends.size == recipients.size
        [:completed, nil]
      elsif successful_sends.empty?
        [:failed, I18n._("No emails were sent successfully.")]
      else
        [:partially_failed, I18n._("Some emails could not be sent.")]
      end

      notify_by_email.update!(successful_sends: successful_sends.join(","), status: status, error_message: error_message, proceed_at: Time.current)
    rescue => e
      Rails.logger.error "[SendNotifyByEmailJob] Batch failed (#{e.class}): #{e.message} (#{e.backtrace&.first})"

      notify_by_email.update(successful_sends: successful_sends.join(","), status: :failed, error_message: _("An unexpected error occurred while sending the email."), proceed_at: Time.current)
    end
  end
end
