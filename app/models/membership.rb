# frozen_string_literal: true

class Membership < ApplicationRecord
  # Team-scoped roles only. "owner" is an instance-scope concept (User#instance_role), not a
  # team-scoped one -- see SPEC-0001 §3.3.
  ROLES = %w[member admin auditor].freeze
  # "manual": granted by an admin. "jit": granted by Pwpush::Identity::GroupMappingResolver from
  # an LDAP/SAML group on login -- see db/migrate/20261207160200_add_source_to_memberships.rb for
  # why the distinction matters (only "jit" memberships are ever auto-resynced/removed).
  SOURCES = %w[manual jit].freeze

  belongs_to :user
  belongs_to :team

  validates :role, presence: true, inclusion: {in: ROLES}
  validates :source, presence: true, inclusion: {in: SOURCES}
  validates :user_id, uniqueness: {scope: :team_id}
end
