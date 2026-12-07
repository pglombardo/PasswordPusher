# frozen_string_literal: true

# Fase 5: SCIM provisioning's actual point (SPEC-0001 -- "de-provisioning automático sem esperar
# o próximo login"). User#active_for_authentication? already blocks a *new* sign-in once
# deactivated_at is set; this ends a session that was already live before the SCIM call landed,
# the same before_action shape as EnforceRequiredMfa.
module EnforceAccountDeactivation
  extend ActiveSupport::Concern

  included do
    before_action :enforce_account_deactivation
  end

  private

  def enforce_account_deactivation
    return unless user_signed_in?
    return unless current_user.deactivated?

    message = _("Your account has been deactivated.")
    sign_out(current_user)

    if request.format.json?
      render json: {error: message}, status: :forbidden
      return
    end

    redirect_to new_user_session_path, alert: message
  end
end
