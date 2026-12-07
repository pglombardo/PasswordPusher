# frozen_string_literal: true

# Created by AuditLog#check_for_anomalies when a view pattern looks like credential leakage or
# insider abuse rather than normal retrieval. Read-only from the UI except for #resolve! --
# nothing here ever blocks access; it is detection, not prevention.
class SecurityAlert < ApplicationRecord
  enum :kind, [:multi_ip_access, :bulk_payload_access, :canary_triggered], validate: true

  belongs_to :push, optional: true
  belongs_to :user, optional: true

  scope :unresolved, -> { where(resolved_at: nil) }

  def resolved?
    resolved_at.present?
  end

  def resolve!
    update!(resolved_at: Time.current)
  end
end
