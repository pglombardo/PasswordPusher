# frozen_string_literal: true

# Plain-Ruby policy objects, Pundit-shaped on purpose (same `initialize(user, record)` signature,
# `user`/`record` readers, `Scope` inner class) -- written this way from the start (Fase 1, in an
# environment without Ruby/Bundler to regenerate Gemfile.lock) so that adding the real `pundit`
# gem later would be a near-zero-diff change. That gem is now in the Gemfile and wired into
# ApplicationController (`include Pundit::Authorization`) -- this base class itself needed no
# change, since Pundit doesn't ship one; writing your own, exactly shaped like this, is its
# documented convention.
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
