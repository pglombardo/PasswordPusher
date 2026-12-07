# frozen_string_literal: true

class ApplicationController < ActionController::Base
  include Pundit::Authorization

  protect_from_forgery unless: -> { request.format.json? }
  add_flash_types :info, :error, :success, :warning
  before_action :set_robots_header
  before_action :configure_permitted_parameters, if: :devise_controller?
  rescue_from Pundit::NotAuthorizedError, with: :user_not_authorized

  include Pwpush::FirstRun
  include SetLocale
  include EnforceRequiredMfa
  include EnforceAccountDeactivation

  private

  def set_robots_header
    response.headers["X-Robots-Tag"] = "noindex, nofollow" if Settings.noindex
  end

  def user_not_authorized
    respond_to do |format|
      format.html { redirect_to(request.referer || root_path, alert: I18n._("You are not authorized to perform this action.")) }
      format.json { render json: {error: "not_authorized"}, status: :forbidden }
    end
  end

  # To add extra fields to Devise registration, add the attribute names to `extra_keys`
  # See: https://stackoverflow.com/questions/64057147/attributes-not-saving-with-devise-and-accepts-nested-attributes-for
  def configure_permitted_parameters
    extra_keys = [:preferred_language]
    signup_keys = extra_keys + []
    devise_parameter_sanitizer.permit(:sign_up, keys: signup_keys)
    devise_parameter_sanitizer.permit(:account_update, keys: extra_keys)
    devise_parameter_sanitizer.permit(:accept_invitation, keys: extra_keys)
  end
end
