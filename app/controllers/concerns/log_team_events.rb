# frozen_string_literal: true

# Governance trail for TeamMembershipsController and Admin::GroupMappingsController -- mirrors
# LogEvents' shape (push-scoped audit logging), but for Team management itself. See
# TeamAuditLog's own comment for why this is a separate model from AuditLog.
module LogTeamEvents
  def log_team_event(team, kind, details)
    team.team_audit_logs.create(kind: kind, user: current_user, details: details, ip: request.remote_ip)
  end
end
