# frozen_string_literal: true

require "password_pusher/env_or_file"

# Rails' built-in encryption (SPEC-0001 §4.6), used only for the LDAP bind password stored on
# AuthenticationSetting. Distinct from Lockbox (config/initializers/lockbox.rb), which encrypts
# push payloads -- the spec deliberately chose ActiveRecord::Encryption for this one field since
# it's already part of Rails, not a new dependency.
#
# Set PWPUSH_AR_ENCRYPTION_PRIMARY_KEY, PWPUSH_AR_ENCRYPTION_DETERMINISTIC_KEY and
# PWPUSH_AR_ENCRYPTION_KEY_DERIVATION_SALT (or their _FILE variants, Docker secrets style, same
# convention as PWPUSH_MASTER_KEY) to use your own keys. To generate them:
#   > rails c
#   > SecureRandom.alphanumeric(32)   # run 3 times, one per key
#
# If unset, a default (insecure, publicly known) set of keys is used so the app still boots --
# same trade-off Lockbox makes for PWPUSH_MASTER_KEY. Unlike Lockbox's payload encryption, this
# key protects a directory service-account password, so using the default in production is worse
# than using Lockbox's default; a warning is logged in that case.
primary_key = PasswordPusher::EnvOrFile.read("PWPUSH_AR_ENCRYPTION_PRIMARY_KEY")
deterministic_key = PasswordPusher::EnvOrFile.read("PWPUSH_AR_ENCRYPTION_DETERMINISTIC_KEY")
key_derivation_salt = PasswordPusher::EnvOrFile.read("PWPUSH_AR_ENCRYPTION_KEY_DERIVATION_SALT")

using_default_keys = primary_key.nil? || deterministic_key.nil? || key_derivation_salt.nil?

ActiveRecord::Encryption.configure(
  primary_key: primary_key || "749b1022e1cb83fb04f3022eacaf3bfef60c6d47f83e6fb41f534a05fc69929f-ar-primary",
  deterministic_key: deterministic_key || "749b1022e1cb83fb04f3022eacaf3bfef60c6d47f83e6fb41f534a05fc69929f-ar-deterministic",
  key_derivation_salt: key_derivation_salt || "749b1022e1cb83fb04f3022eacaf3bfef60c6d47f83e6fb41f534a05fc69929f-ar-salt"
)

if using_default_keys && Rails.env.production?
  Rails.logger.warn(
    "[pwpush] ActiveRecord::Encryption is using its default (publicly known) keys in production. " \
    "If LDAP/SAML is configured, its bind password / signing secrets are not really protected at rest. " \
    "Set PWPUSH_AR_ENCRYPTION_PRIMARY_KEY, PWPUSH_AR_ENCRYPTION_DETERMINISTIC_KEY and " \
    "PWPUSH_AR_ENCRYPTION_KEY_DERIVATION_SALT."
  )
end
