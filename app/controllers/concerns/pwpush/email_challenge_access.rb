# frozen_string_literal: true

module Pwpush
  module EmailChallengeAccess
    extend ActiveSupport::Concern

    COOKIE_TTL = EmailChallenge::TTL

    private

    def email_challenge_cookie_name(record)
      "#{record.url_token}-ar"
    end

    def email_challenge_verified?(record)
      return true unless record.authenticated_recipients_enabled?

      email_challenge_cookie_data(record).present?
    end

    def set_email_challenge_cookie(record, challenge)
      cookies[email_challenge_cookie_name(record)] = {
        value: email_challenge_verifier.generate(
          {"id" => record.id, "type" => record.class.name, "challenge_id" => challenge.id},
          expires_in: COOKIE_TTL
        ),
        expires: COOKIE_TTL.from_now,
        secure: Settings.secure_cookies,
        httponly: true,
        same_site: :strict
      }
    end

    def clear_email_challenge_cookie(record)
      cookies.delete email_challenge_cookie_name(record)
    end

    def email_challenge_verifier
      @email_challenge_verifier ||= ActiveSupport::MessageVerifier.new(
        Rails.application.secret_key_base,
        digest: "SHA256",
        serializer: JSON
      )
    end

    def issue_email_challenge_for(record)
      email = EmailChallenge.normalize_email(params[:email])

      if record.recipient_email_allowed?(email)
        _challenge, code = EmailChallenge.issue!(
          challengable: record,
          email: email,
          request_ip: request.remote_ip,
          user_agent: request.env["HTTP_USER_AGENT"].to_s[0, 255]
        )
        SendEmailChallengeJob.perform_later(record, email, code)
        log_event(record, :email_challenge_requested)
      end

      flash[:notice] = _("If that email address is authorized, a verification code has been sent.")
    end

    def verify_email_challenge_for(record)
      email = EmailChallenge.normalize_email(params[:email])
      code = params[:otp].to_s

      challenge = EmailChallenge.active
        .where(challengable: record, email_digest: EmailChallenge.email_digest_for(email))
        .order(created_at: :desc)
        .first

      if challenge&.verify!(code)
        set_email_challenge_cookie(record, challenge)
        log_event(record, :email_challenge_verified)
        true
      else
        log_event(record, :email_challenge_failed)
        false
      end
    end

    def email_challenge_cookie_data(record)
      cookie = cookies[email_challenge_cookie_name(record)]
      return if cookie.blank?

      data = email_challenge_verifier.verify(cookie)
      return unless data["id"] == record.id && data["type"] == record.class.name

      data
    rescue ActiveSupport::MessageVerifier::InvalidSignature
      nil
    end

    def redirect_unless_email_challenge_required
      @push.check_limits
      return if !@push.expired? && @push.authenticated_recipients_enabled?

      redirect_to push_path(@push.url_token)
    end
  end
end
