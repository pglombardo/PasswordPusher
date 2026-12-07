# frozen_string_literal: true

# Fase 5: SCIM provisioning (RFC 7643/7644). One bearer token for the whole instance, stored on
# AuthenticationSetting -- see AuthenticationSetting#scim_bearer_token_valid?/
# #regenerate_scim_bearer_token! for how it's hashed/compared, the same digest+hint shape as
# User's own API token (Pwpush::TokenAuthentication). This is a pure machine client: no session,
# no CSRF (ApplicationController already skips protect_from_forgery for request.format.json?,
# and every SCIM response/request here is JSON), no Devise sign_in.
module Scim
  class BaseController < ApplicationController
    SCIM_CONTENT_TYPE = "application/scim+json"
    SCHEMA_ERROR = "urn:ietf:params:scim:api:messages:2.0:Error"

    prepend_before_action :require_scim_authentication

    rescue_from ActiveRecord::RecordInvalid do |exception|
      render_scim_error(status: 400, detail: exception.record.errors.full_messages.join(", "))
    end

    rescue_from ActiveRecord::RecordNotFound do
      render_scim_error(status: 404, detail: "Resource not found")
    end

    private

    def require_scim_authentication
      @authentication_setting = AuthenticationSetting.current
      return render_scim_error(status: 403, detail: "SCIM provisioning is not enabled") unless @authentication_setting.scim_ready?

      token = request.headers.fetch("Authorization", "").split(" ").last
      return render_scim_error(status: 401, detail: "Invalid bearer token") unless @authentication_setting.scim_bearer_token_valid?(token)
    end

    def render_scim_error(status:, detail:)
      render json: {schemas: [SCHEMA_ERROR], status: status.to_s, detail: detail}, status: status, content_type: SCIM_CONTENT_TYPE
    end

    def render_scim(resource, status: :ok)
      render json: resource, status: status, content_type: SCIM_CONTENT_TYPE
    end

    def render_scim_list(resources, total:)
      render_scim({
        schemas: ["urn:ietf:params:scim:api:messages:2.0:ListResponse"],
        totalResults: total,
        itemsPerPage: resources.size,
        startIndex: start_index,
        Resources: resources
      })
    end

    def start_index
      value = params[:startIndex].to_i
      value > 0 ? value : 1
    end

    def requested_count
      value = params[:count].to_i
      value > 0 ? [value, 100].min : 100
    end

    def log_scim_event(event, detail:, user: nil)
      AuthenticationEvent.create!(event: event, provider: "scim", user: user, detail: detail, ip: request.remote_ip)
    end
  end
end
