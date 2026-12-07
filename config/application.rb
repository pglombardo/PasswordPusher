# rubocop:disable Rails/Output
# frozen_string_literal: true

require_relative "boot"

require "rails/all"
require "version"
require_relative "../lib/password_pusher/trusted_proxy_headers"

# Require the gems listed in Gemfile, including any gems
# you've limited to :test, :development, or :production.
Bundler.require(*Rails.groups)

# cssbundling-rails attaches `css:build` to `test:prepare`, `assets:precompile`, etc. That runs
# `yarn build:css` → build_themes.js unless SKIP_CSS_BUILD is set.
#
# Policy: skip the rake CSS build in test so the suite stays fast. Development `bin/dev` uses the
# CSS watcher; do not skip on development `assets:precompile` or Propshaft will fingerprint stale
# `app/assets/builds/application-*.css` (leftover `../flags/` URLs warn for every icon).
# In production (Docker, Hatchbox, etc.), build only the active theme (PWP__THEME).
# CI/test jobs can run `yarn build:css:single` where digested CSS is required.
# Local full rebuild of every theme: `yarn build:css:all` manually.
if ENV["RAILS_ENV"] == "production"
  ENV["BUILD_CSS_SINGLE"] ||= "1"
elsif ENV["RAILS_ENV"] == "test"
  ENV["SKIP_CSS_BUILD"] ||= "1"
end

module PasswordPusher
  class Application < Rails::Application
    # Initialize configuration defaults for originally generated Rails version.
    config.load_defaults 8.0
    config.active_support.cache_format_version = 7.0

    # Framework fallback. Request-time values come from Settings.files
    # blob_urls_expire_in / direct_upload_urls_expire_in (Pwpush::FileLimits).
    config.active_storage.urls_expire_in = 5.minutes
    config.active_storage.routes_prefix = "/pfb"

    # Please, add to the `ignore` list any other `lib` subdirectories that do
    # not contain `.rb` files, or that should not be reloaded or eager loaded.
    # Common ones are `templates`, `generators`, or `middleware`, for example.
    config.autoload_lib(ignore: %w[assets tasks pwpush/generator/wordlists])
    config.middleware.insert_before ActionDispatch::RemoteIp, PasswordPusher::TrustedProxyHeaders

    # Configuration for the application, engines, and railties goes here.
    #
    # These settings can be overridden in specific environments using the files
    # in config/environments, which are processed later.
    #
    # config.time_zone = "Central Time (US & Canada)"
    # config.eager_load_paths << Rails.root.join("extras")

    # https://github.com/rails/mission_control-jobs?tab=readme-ov-file#custom-authentication
    # Use the ApplicationController for authentication
    config.mission_control.jobs.base_controller_class = "ApplicationController"
    config.mission_control.jobs.http_basic_auth_enabled = false

    config.active_storage.variant_processor = :disabled

    # We already authenticate /admin routes
    ::MissionControl::Jobs.http_basic_auth_enabled = false if defined?(::MissionControl::Jobs)

    puts "Password Pusher Version: #{Version.current}"
  end

  # Grant system admin to a user by email
  #
  # @param email [String] the email of the user to grant system admin
  # @return [Boolean] true if the user was found and granted system admin, false otherwise
  def self.grant_system_admin!(email)
    user = User.find_by(email: email)
    if user
      # `admin` is attr_readonly, so this write has always been a no-op for existing (persisted)
      # users -- see Admin::UsersController#promote for the raw-SQL workaround used there.
      # `instance_role` is a normal column and is the source of truth read by User#admin?/#owner?
      # (SPEC-0001 §5), so this now actually grants system admin, which it previously didn't for
      # anyone but a brand new record.
      user.update!(admin: true, instance_role: "owner")
      Rails.logger.info "Granted system admin to #{email}!"
      true
    else
      Rails.logger.error "Could not find user with email: #{email}"
      false
    end
  end

  # Revoke system admin from a user by email
  #
  # @param email [String] the email of the user to revoke system admin
  # @return [Boolean] true if the user was found and revoked system admin, false otherwise
  def self.revoke_system_admin!(email)
    user = User.find_by(email: email)
    if user
      user.update!(admin: false, instance_role: "member")
      Rails.logger.info "Revoked system admin from #{email}!"
      true
    else
      Rails.logger.error "Could not find user with email: #{email}"
      false
    end
  end
end

# rubocop:enable Rails/Output
