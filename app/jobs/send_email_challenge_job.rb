# frozen_string_literal: true

class SendEmailChallengeJob < ApplicationJob
  queue_as :default

  retry_on Net::SMTPServerBusy, Net::OpenTimeout, Timeout::Error, Errno::ECONNRESET,
    wait: :polynomially_longer, attempts: 3

  def perform(challengable, email, code)
    mail = EmailChallengeMailer.with(challengable: challengable, email: email, code: code).otp
    mail.message.raise_delivery_errors = true
    mail.deliver_now
  end
end
