# frozen_string_literal: true

module Pwpush
  module NotifiableByEmail
    extend ActiveSupport::Concern
    MAX_NOTIFY_BY_EMAILS = 5

    included do
      attr_accessor :notify_by_email_skip_limit_validation

      has_encrypted :notify_emails_to, :notify_emails_to_locale

      has_many :notify_by_emails_audit_logs, -> { where(kind: :creation_email_send) }, class_name: "AuditLog", dependent: :destroy
      has_many :notify_by_emails, through: :notify_by_emails_audit_logs

      validate :validate_notify_emails_to_fields, on: :create
      validate :validate_notify_recipients, on: :create, if: -> { notify_recipients && notify_emails_to.present? }

      validate :notify_emails_to_for_update, on: :update
      validate :notify_emails_to_locale_for_update, on: :update
      validate :notify_recipients_for_update, on: :update

      def valid_notify_by_email?
        errors.clear

        validate_notify_emails_to_fields
        validate_notify_emails_to_presence
        validate_notify_recipients

        errors.empty?
      end

      ## notify_emails_to_list
      #
      # Returns the notify_emails_to value as a sanitized array of email
      # addresses. Each address has surrounding whitespace and any embedded
      # CR/LF characters removed. Blank entries are dropped.
      #
      # This is the safe accessor to use when handing addresses to ActionMailer
      # so SMTP delivery can never be tripped up by stray "\n" or "\r" in the
      # stored value (see mail-2.9 SmtpEnvelope#validate_addr).
      #
      # @return [Array<String>]
      def notify_emails_to_list
        self.class.sanitize_notify_emails(notify_emails_to)
      end
    end

    class_methods do
      def human_attribute_name(attribute, options = {})
        case attribute.to_sym
        when :notify_emails_to
          _("Recipient emails")
        when :notify_emails_to_locale
          _("Notification language")
        else
          super
        end
      end

      ## sanitize_notify_emails
      #
      # Splits a comma-separated email string and returns a sanitized array
      # with whitespace and CR/LF characters stripped from each entry. Blank
      # entries are dropped.
      #
      # @param value [String, nil]
      # @return [Array<String>]
      def sanitize_notify_emails(value)
        return [] if value.blank?

        value.to_s.split(",").map { |email| email.gsub(/[\r\n]+/, "").strip }.reject(&:blank?)
      end
    end

    private

    def notify_by_email_available?
      Settings.notify_by_email_available?
    end

    # All validations for the notify_emails_to and notify_emails_to_locale attributes
    #
    # @param required [Boolean] true if the notify_emails_to attribute is required, false otherwise
    # @return [nil]
    def validate_notify_emails_to_fields
      ActiveModel::Validations::InclusionValidator.new(
        attributes: :notify_emails_to_locale,
        in: I18n.available_locales.map(&:to_s),
        allow_blank: true
      ).validate(self)

      return unless notify_emails_to.present?

      normalize_notify_emails_to

      MultipleEmailsValidator.new(attributes: :notify_emails_to)
        .validate(self)

      validate_user_presence_for_notify_emails_to_fields
    end

    def validate_user_presence_for_notify_emails_to_fields
      unless user.present?
        errors.add(:notify_emails_to, _("are not allowed for pushes created by anonymous users")) if notify_emails_to.present?
        errors.add(:notify_emails_to_locale, _("is not allowed for pushes created by anonymous users")) if notify_emails_to_locale.present?
      end
    end

    def validate_notify_emails_to_presence
      ActiveModel::Validations::PresenceValidator.new(
        attributes: :notify_emails_to,
        message: :blank
      ).validate(self)
    end

    def validate_notify_recipients
      validate_notify_by_email_availability
      validate_user_total_email_limit
      validate_notify_by_email_limit
      notify_recipients_custom_validations
      validate_user_presence_for_notify_recipients
    end

    def validate_user_presence_for_notify_recipients
      unless user.present?
        errors.add(:notify_recipients, _("is not allowed for pushes created by anonymous users")) if notify_recipients.present?
      end
    end

    def validate_user_total_email_limit
      if user.present? && user.email_limit_reached? && !notify_by_email_skip_limit_validation
        errors.add(:base, _("The maximum number of emails has been reached for today"))
      end
    end

    def validate_notify_by_email_availability
      unless notify_by_email_available?
        errors.add(:base, _("Notify by email feature is not available"))
        errors.add(:notify_emails_to, _("cannot be used when notify by email feature is not available")) if notify_emails_to.present?
        errors.add(:notify_emails_to_locale, _("cannot be used when notify by email feature is not available")) if notify_emails_to_locale.present?
        errors.add(:notify_recipients, _("cannot be used when notify by email feature is not available")) if notify_recipients.present?
      end
    end

    def validate_notify_by_email_limit
      return if notify_by_email_skip_limit_validation
      return if notify_emails_to.blank?

      # This validation is done by multiple_emails validator
      return if notify_by_emails.none?

      new_count = notify_emails_to.split(",").count
      remaining = MAX_NOTIFY_BY_EMAILS - total_emails_count

      if new_count > remaining
        errors.add(:base, _("You can notify up to %{count} email(s) and you have already sent emails to %{total_count} recipients") % {count: MAX_NOTIFY_BY_EMAILS, total_count: total_emails_count})
      end
    end

    def total_emails_count
      return 0 if notify_by_emails.none?

      notify_by_emails.sum(&:recipients_count)
    end

    ## normalize_notify_emails_to
    #
    # Rewrites the notify_emails_to attribute so the persisted value is
    # always a clean, comma-separated list. This guards against malformed
    # input (e.g. trailing newlines pasted into the form) reaching SMTP.
    #
    # @return [nil]
    def normalize_notify_emails_to
      return nil if notify_emails_to.blank?

      sanitized = self.class.sanitize_notify_emails(notify_emails_to).join(", ")
      self.notify_emails_to = sanitized if sanitized != notify_emails_to

      nil
    end

    ## notify_emails_to_for_update
    #
    # It prevents the notify_emails_to attribute from being updated
    #
    # @return [nil]
    def notify_emails_to_for_update
      errors.add(:notify_emails_to, _("cannot be updated")) if will_save_change_to_notify_emails_to?
    end

    ## notify_emails_to_locale_for_update
    #
    # It prevents the notify_emails_to_locale attribute from being updated
    #
    # @return [nil]
    def notify_emails_to_locale_for_update
      errors.add(:notify_emails_to_locale, _("cannot be updated")) if will_save_change_to_notify_emails_to_locale?
    end

    ## notify_recipients_for_update
    #
    # Prevents the notify_recipients attribute from being updated after create.
    #
    # @return [nil]
    def notify_recipients_for_update
      if will_save_change_to_notify_recipients?
        errors.add(:notify_recipients, :cannot_be_updated)
      end
    end

    # Override this method in the model to add custom validations
    def notify_recipients_custom_validations
      nil
    end
  end
end
