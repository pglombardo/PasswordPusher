# frozen_string_literal: true

# SPEC-0001 Fase 1: pushes gain an optional team_id. Nullable by design -- a push created before
# Fase 1 ships, or by an operator who opts out of teams entirely, stays a "personal" push outside
# any team. 20261207150600_backfill_default_team.rb assigns existing pushes to the Default team.
class AddTeamToPushes < ActiveRecord::Migration[8.1]
  def change
    add_reference :pushes, :team, foreign_key: true, index: true
  end
end
