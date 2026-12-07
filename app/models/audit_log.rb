# frozen_string_literal: true

class AuditLog < ApplicationRecord
  MAX_AUDIT_LOGS_PER_PUSH_OR_PULL = 2000

  enum :kind, [:creation, :view, :failed_view, :expire, :failed_passphrase, :admin_view, :owner_view, :edit, :creation_email_send], validate: true

  belongs_to :push
  belongs_to :user, optional: true

  has_one :notify_by_email, dependent: :destroy

  with_options on: :create, if: :creation_email_send? do |create|
    create.before_validation :build_associated_notify_by_email

    create.validates :user, presence: true
  end

  VIEW_KINDS = %w[view failed_view admin_view owner_view].freeze

  after_create_commit :record_prometheus_metrics
  after_create_commit :check_for_anomalies

  def subject_name
    user&.email || "❓"
  end

  private

  # Detection, never prevention -- see SecurityAlert's own comment. Runs on every view-ish audit
  # log, so each check must stay index-backed and cheap, and must never raise into the actual
  # retrieval request.
  def check_for_anomalies
    return unless VIEW_KINDS.include?(kind)

    check_canary_triggered
    check_multi_ip_access
    check_bulk_access_by_user
  rescue => error
    Rails.logger.error "[AuditLog#check_for_anomalies] #{error.class}: #{error.message}"
  end

  def check_canary_triggered
    return unless push.is_canary?

    SecurityAlert.create!(kind: :canary_triggered, push: push, user: user, details: "viewed from #{ip.presence || "unknown IP"}")

    begin
      CanaryAlertMailer.with(push: push, audit_log: self).triggered.deliver_later
    rescue => error
      Rails.logger.error "[AuditLog#check_canary_triggered] mail delivery failed: #{error.class}: #{error.message}"
    end
  end

  MULTI_IP_WINDOW = 5.minutes
  MULTI_IP_THRESHOLD = 5

  def check_multi_ip_access
    return if ip.blank?

    recent_ips = push.audit_logs.where(kind: VIEW_KINDS, created_at: MULTI_IP_WINDOW.ago..).distinct.count(:ip)
    return if recent_ips < MULTI_IP_THRESHOLD

    already_alerted = SecurityAlert.unresolved.multi_ip_access.where(push: push, created_at: MULTI_IP_WINDOW.ago..).exists?
    return if already_alerted

    SecurityAlert.create!(kind: :multi_ip_access, push: push, details: "#{recent_ips} distinct IPs within #{MULTI_IP_WINDOW.inspect}")
  end

  BULK_ACCESS_WINDOW = 10.minutes
  BULK_ACCESS_THRESHOLD = 10

  def check_bulk_access_by_user
    return if user.nil?

    recent_pushes = AuditLog.where(user: user, kind: VIEW_KINDS, created_at: BULK_ACCESS_WINDOW.ago..).distinct.count(:push_id)
    return if recent_pushes < BULK_ACCESS_THRESHOLD

    already_alerted = SecurityAlert.unresolved.bulk_payload_access.where(user: user, created_at: BULK_ACCESS_WINDOW.ago..).exists?
    return if already_alerted

    SecurityAlert.create!(kind: :bulk_payload_access, user: user, details: "#{recent_pushes} distinct pushes viewed within #{BULK_ACCESS_WINDOW.inspect}")
  end

  def record_prometheus_metrics
    return unless Pwpush::Metrics.enabled?

    if creation?
      Pwpush::Metrics.increment(
        :pushes_created,
        labels: {kind: push.kind, authenticated: user.present?}
      )
      record_file_metrics if push.file?
    elsif %w[view failed_view expire failed_passphrase admin_view owner_view].include?(kind)
      Pwpush::Metrics.increment(
        :retrievals,
        labels: {kind: push.kind, event: kind}
      )
    end
  rescue => error
    Rails.logger.debug { "Prometheus audit metric failed: #{error.class}: #{error.message}" }
  end

  def record_file_metrics
    files = push.files.attachments.includes(:blob)
    Pwpush::Metrics.increment(:uploaded_files, value: files.size)
    Pwpush::Metrics.increment(:uploaded_file_bytes, value: files.sum { |file| file.blob.byte_size })
  end

  def build_associated_notify_by_email
    build_notify_by_email(
      recipients: push.notify_by_email_recipients,
      locale: push.notify_by_email_locale
    )
  end
end
