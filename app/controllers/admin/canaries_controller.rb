# frozen_string_literal: true

module Admin
  # Plants and manages canary/honeytoken pushes -- a push nobody should ever legitimately view.
  # If one is, AuditLog#check_canary_triggered fires a SecurityAlert and emails every instance
  # admin immediately. Deliberately a plain Push (is_canary: true) so it reuses every bit of the
  # existing view/expiry/audit machinery instead of needing its own.
  class CanariesController < ::AdminController
    before_action :set_push, only: [:destroy]

    def index
      @canaries = Push.where(is_canary: true).includes(:user).order(created_at: :desc)
      @trigger_counts = SecurityAlert.where(push_id: @canaries.map(&:id), kind: :canary_triggered).group(:push_id).count
    end

    def new
      @push = Push.new(kind: "text")
    end

    def create
      @push = Push.new(canary_params)
      @push.kind = "text"
      @push.is_canary = true
      @push.user = current_user
      @push.deletable_by_viewer = false
      @push.expire_after_days = Settings.pw.expire_after_days_max
      @push.expire_after_views = Settings.pw.expire_after_views_max

      if @push.save
        redirect_to admin_canaries_path, notice: _("Canary planted. Share this link somewhere only an attacker or a leak would find it: %{url}") % {url: helpers.secret_url(@push)}
      else
        render :new, status: :unprocessable_entity
      end
    end

    def destroy
      @push.destroy
      redirect_to admin_canaries_path, notice: _("Canary removed.")
    end

    private

    def set_push
      # Push#to_param returns url_token, not id -- admin_canary_path(push) builds its :id param
      # from that, so lookups here must match it, not the primary key.
      @push = Push.where(is_canary: true).find_by!(url_token: params[:id])
    end

    def canary_params
      params.require(:push).permit(:name, :payload, :note)
    end
  end
end
