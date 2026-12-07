# frozen_string_literal: true

class User < ApplicationRecord
  include Pwpush::TokenAuthentication
  include User::TotpAuthentication

  # Include default devise modules. Others available are:
  # :timeoutable and :omniauthable
  # Email-based modules (:confirmable, :lockable, :recoverable) are added when
  # Settings.enable_user_account_emails is true (requires SMTP in config/settings.yml).
  devise_modules = [:database_authenticatable, :registerable, :rememberable, :validatable, :trackable, :timeoutable]
  devise_modules += [:confirmable, :lockable, :recoverable] if Settings.enable_user_account_emails
  devise(*devise_modules)

  has_many :pushes, dependent: :destroy
  has_many :memberships, dependent: :destroy
  has_many :teams, through: :memberships
  has_many :external_identities, dependent: :destroy

  # Instance-wide roles (SPEC-0001 §3.3). "member" (the default) carries no instance-wide
  # privilege -- authorization falls through to team-scoped Memberships for those users.
  INSTANCE_ROLES = %w[owner admin auditor member].freeze
  validates :instance_role, presence: true, inclusion: {in: INSTANCE_ROLES}

  attr_readonly :admin
  after_create_commit :record_prometheus_signup

  # `admin` (the boolean column) is a deprecated alias kept for one release (SPEC-0001 §5): the
  # source of truth is now `instance_role`. Admin::UsersController#promote/#revoke, the first-run
  # flow and PasswordPusher.grant_system_admin!/revoke_system_admin! dual-write both columns, so
  # `User.where(admin: true)`-style queries elsewhere stay accurate for this release.
  #
  # True for both "owner" and "admin" instance roles: today's single admin tier (the only one the
  # existing /admin UI grants, via #promote) always meant full instance control, which maps to
  # "owner"; "admin" is the new, more limited instance-scoped tier Fase 2/3 LDAP/SAML group
  # mapping can grant, and it must also pass the existing `admin?` route/view gates.
  def admin?
    instance_role.in?(%w[owner admin])
  end

  # Stricter than #admin?: only the top instance tier. Reserved for the Fase 4 break-glass local
  # login and for configuring LDAP/SAML/Teams (SPEC-0001 §3.3) -- not wired into any gate yet.
  def owner?
    instance_role == "owner"
  end

  # Fase 5: SCIM deprovisioning (Scim::UsersController sets/clears deactivated_at). Independent
  # of Devise's :lockable -- that module is only mixed into devise_modules above when
  # Settings.enable_user_account_emails is on, so relying on #lock_access!/#access_locked? here
  # would make SCIM deactivation silently no-op on instances that run without SMTP configured.
  # Blocks a *new* sign-in; ApplicationController#enforce_deactivation! (SPEC-0001 Fase 5) ends an
  # already-live session the same way enforce_sso's break-glass check ends one on each request.
  def deactivated?
    deactivated_at.present?
  end

  def active_for_authentication?
    super && !deactivated?
  end

  def inactive_message
    deactivated? ? :deactivated : super
  end

  # Returns true when the user has hit the daily cap on notification emails
  # (Settings.notify_by_email.daily_limit).
  #
  # Semantics:
  # * nil  -> no cap (feature is unlimited for this user)
  # * 0    -> feature disabled (always treated as "limit reached")
  # * >0   -> compare to today's dispatch count
  def email_limit_reached?
    limit = Settings.notify_by_email&.daily_limit
    return false if limit.nil?
    return true if limit.to_i.zero?

    email_sent_count_reset_at.present? &&
      !email_sent_count_reset_at.before?(Time.current.beginning_of_day) &&
      email_sent_count >= limit.to_i
  end

  private

  def record_prometheus_signup
    Pwpush::Metrics.increment(
      :authentication_events,
      labels: {event: "signup", mfa: otp_required_for_login?}
    )
  end
end
