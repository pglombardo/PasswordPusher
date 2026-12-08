# frozen_string_literal: true

module Pwpush
  module AuthenticatedRecipients
    extend ActiveSupport::Concern

    included do
      has_many :email_challenges, as: :challengable, dependent: :destroy

      validate :authenticated_recipients_for_creation, on: :create
      validate :authenticated_recipients_for_update, on: :update
    end

    def recipient_email_allowed?(email)
      return false if notify_emails_to_list.empty?

      normalized = EmailChallenge.normalize_email(email)
      return false if normalized.blank?

      notify_emails_to_list.any? { |allowed| EmailChallenge.normalize_email(allowed) == normalized }
    end

    def authenticated_recipients_enabled?
      authenticated_recipients == true
    end

    def notify_emails_to_list
      return [] if notify_emails_to.blank?

      notify_emails_to.to_s.split(",").map { |address| address.gsub(/[\r\n]+/, "").strip }.reject(&:blank?)
    end

    private

    def authenticated_recipients_for_creation
      return unless authenticated_recipients

      unless Settings.authenticated_recipients.enabled
        errors.add(:authenticated_recipients, _("is not available"))
        return
      end

      if user.blank?
        errors.add(:authenticated_recipients, _("is not allowed for pushes created by anonymous users"))
        return
      end

      if notify_emails_to.blank?
        errors.add(:authenticated_recipients, _("requires recipient emails"))
      end
    end

    def authenticated_recipients_for_update
      return unless will_save_change_to_authenticated_recipients?

      errors.add(:authenticated_recipients, _("cannot be updated"))
    end
  end
end
