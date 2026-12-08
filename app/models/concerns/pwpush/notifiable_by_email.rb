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

      validate -> { validate_notify_emails_to_fields(required: false) }, on: :create

      validate :notify_emails_to_for_update, on: :update
      validate :notify_emails_to_locale_for_update, on: :update
      validate :notify_recipients_for_update, on: :update

      def valid_notify_by_email?
        errors.clear

        validate_notify_emails_to_fields(required: true)

        errors.empty?
      end

      def notify_by_email_allowed_for?(cur_user)
        notify_by_email_available? && cur_user.present? && (!persisted? || (cur_user == user))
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
    end

    private

    def notify_by_email_available?
      Settings.notify_by_email_available?
    end

    # All validations for the notify_emails_to and notify_emails_to_locale attributes
    #
    # @param required [Boolean] true if the notify_emails_to attribute is required, false otherwise
    # @return [nil]
    def validate_notify_emails_to_fields(required:)
      validate_notify_emails_to_presence if required

      ActiveModel::Validations::InclusionValidator.new(
        attributes: :notify_emails_to_locale,
        in: I18n.available_locales.map(&:to_s),
        allow_blank: true
      ).validate(self)

      return unless notify_emails_to.present?

      MultipleEmailsValidator.new(attributes: :notify_emails_to)
        .validate(self)

      validate_notify_by_email_allowed_for_user
      validate_notify_by_email_availability
      validate_notify_by_email_limit unless notify_by_email_skip_limit_validation
    end

    def validate_notify_emails_to_presence
      unless notify_emails_to.present?
        errors.add(:notify_emails_to, :blank)
      end
    end

    def validate_notify_by_email_allowed_for_user
      if user.present?
        if user.email_limit_reached? && !notify_by_email_skip_limit_validation
          errors.add(:base, _("The maximum number of emails has been reached for today"))
        end
      else
        errors.add(:notify_emails_to, _("are not allowed for pushes created by anonymous users")) if notify_emails_to.present?
        errors.add(:notify_emails_to_locale, _("is not allowed for pushes created by anonymous users")) if notify_emails_to_locale.present?
      end
    end

    def validate_notify_by_email_availability
      unless notify_by_email_available?
        errors.add(:notify_emails_to, _("are not available")) if notify_emails_to.present?
        errors.add(:notify_emails_to_locale, _("is not available")) if notify_emails_to_locale.present?
        errors.add(:base, _("Notify by email feature is not enabled"))

        return
      end

      notify_emails_to_custom_validations
    end

    def validate_notify_by_email_limit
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

    def notify_recipients_for_update
      errors.add(:notify_recipients, _("cannot be updated")) if will_save_change_to_notify_recipients?
    end

    # Override this method in the model to add custom validations
    def notify_emails_to_custom_validations
      nil
    end
  end
end
