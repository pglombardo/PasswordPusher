# frozen_string_literal: true

class EmailChallengeMailer < ApplicationMailer
  def otp
    @code = params[:code]
    challengable = params[:challengable]
    locale = challengable.notify_emails_to_locale.presence || I18n.default_locale

    I18n.with_locale(locale) do
      mail(
        to: params[:email],
        subject: _("Your verification code")
      )
    end
  end
end
