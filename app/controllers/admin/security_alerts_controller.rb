# frozen_string_literal: true

module Admin
  class SecurityAlertsController < ::AdminController
    def index
      @security_alerts = SecurityAlert.includes(:push, :user).order(created_at: :desc).page(params[:page])
    end

    def resolve
      SecurityAlert.find(params[:id]).resolve!
      redirect_to admin_security_alerts_path, notice: _("Alert resolved.")
    end
  end
end
