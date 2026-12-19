# frozen_string_literal: true

# Unmatched /api/v2/* paths always return JSON 404. ActionController::API
# avoids CSRF, session auth, MFA, and first-run callbacks from
# Api::BaseController that would 401/403/422 instead of 404.
class Api::V2::CatchAllController < ActionController::API
  def show
    render json: {error: "not-found"}, status: :not_found
  end
end
