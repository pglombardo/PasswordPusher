# frozen_string_literal: true

# rubocop:disable Layout/LineLength
def load_legacy_environment_variables
  # Check for Legacy Environment Variables (to be deprecated)
  deprecations_detected = false

  legacy_options = %i[]

  legacy_options.each do |option|
    next if Settings.send(option).nil?

    Rails.logger.warn("The setting (#{option}) has been DEPRECATED and will be removed in a future version.")
    deprecations_detected = true
  end

  # Example Usage:
  # # Legacy environment variable: EXPIRE_AFTER_DAYS_DEFAULT
  # # Deprecated in October 2022
  # if ENV.key?('EXPIRE_AFTER_DAYS_DEFAULT')
  #   Rails.logger.warn("The environment variable EXPIRE_AFTER_DAYS_DEFAULT has been deprecated and will be removed in a future version.\n" \
  #                     'Please change this environment variable to PWP__EXPIRE_AFTER_DAYS_DEFAULT or switch to a custom settings.yml entirely.')
  #   Settings.pw.expire_after_days_default = ENV['EXPIRE_AFTER_DAYS_DEFAULT'].to_i
  #   deprecations_detected = true
  # end

  return unless deprecations_detected

  Rails.logger.warn("Deprecations detected: Please see the documentation for the latest updates: https://docs.pwpush.com")
end

# Prepend defaults to the Settings object in case users are missing some of the latest settings
Settings.prepend_source!(Rails.root.join("config/defaults/settings.yml").to_s)
Settings.reload!
load_legacy_environment_variables

# rubocop:enable Layout/LineLength

module SettingsExtensions
  def notify_by_email_available?
    notify_by_email&.enabled &&
      !disable_logins &&
      mail&.smtp_address.present?
  end

  def authenticated_recipients_available?
    authenticated_recipients&.enabled &&
      !disable_logins &&
      mail&.smtp_address.present?
  end
end

Settings.extend(SettingsExtensions)

# Prepend so we override Config's theme_mode reader (extend alone loses to
# singleton methods Config defines on Settings).
module ThemeModeExtension
  THEME_MODES = %w[auto light dark].freeze

  def theme_mode
    raw = super.to_s.strip.downcase
    THEME_MODES.include?(raw) ? raw : "auto"
  end

  def theme_mode_locked?
    theme_mode != "auto"
  end
end

Settings.singleton_class.prepend(ThemeModeExtension)
