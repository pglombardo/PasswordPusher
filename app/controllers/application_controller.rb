# frozen_string_literal: true

class ApplicationController < ActionController::Base
  protect_from_forgery with: :exception, prepend: true
  rescue_from ActionController::InvalidAuthenticityToken, with: :handle_invalid_authenticity_token
  add_flash_types :info, :error, :success, :warning
  before_action :set_robots_header
  before_action :configure_permitted_parameters, if: :devise_controller?

  include Pwpush::FirstRun
  include SetLocale
  include EnforceRequiredMfa

  private

  def handle_invalid_authenticity_token
    if json_or_api_request?
      head :unprocessable_content
    elsif sign_out_request?
      sign_out(:user) if user_signed_in?
      redirect_to after_sign_out_path_for(:user), alert: _("Your session expired. Please try again.")
    else
      redirect_back fallback_location: root_path, alert: _("Your session expired. Please try again.")
    end
  end

  def json_or_api_request?
    request.format.json? || request.path.start_with?("/api/")
  end

  def sign_out_request?
    is_a?(Devise::SessionsController) && action_name == "destroy"
  end

  def set_robots_header
    response.headers["X-Robots-Tag"] = "noindex, nofollow" if Settings.noindex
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
