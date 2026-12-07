# frozen_string_literal: true

# Plain-Ruby policy objects, Pundit-shaped on purpose (same `initialize(user, record)` signature,
# `user`/`record` readers, `Scope` inner class) but not depending on the `pundit` gem.
#
# Why not the real gem: this Fase 1 pass was done in an environment without Ruby/Bundler
# available, so Gemfile.lock can't be regenerated safely (hand-editing it risks silently invalid
# checksums and breaking `bundle install --deployment` / CI). These classes are written so that
# adding `gem "pundit"` and swapping this base class for `include Pundit::Authorization` later is
# a near-zero-diff change -- see SPEC-0001 §4.2.
#
# Deliberately NOT wired into any controller yet (no `authorize` calls added to PushesController /
# Admin::UsersController in this pass): each subclass is unit-tested in isolation instead, so
# Fase 1 adds zero behavior change to existing controllers. Wiring is the natural next step once
# the real gem is in place.
class ApplicationPolicy
  attr_reader :user, :record

  def initialize(user, record)
    @user = user
    @record = record
  end

  def index? = false

  def show? = false

  def create? = false

  def new? = create?

  def update? = false

  def edit? = update?

  def destroy? = false

  class Scope
    attr_reader :user, :scope

    def initialize(user, scope)
      @user = user
      @scope = scope
    end

    def resolve
      raise NotImplementedError, "#{self.class} must implement #resolve"
    end
  end
end
