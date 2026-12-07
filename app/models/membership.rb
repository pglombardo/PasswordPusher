# frozen_string_literal: true

class Membership < ApplicationRecord
  # Team-scoped roles only. "owner" is an instance-scope concept (User#instance_role), not a
  # team-scoped one -- see SPEC-0001 §3.3.
  ROLES = %w[member admin auditor].freeze
  # "manual": granted by an admin. "jit": granted by Pwpush::Identity::GroupMappingResolver from
  # an LDAP/SAML/OIDC group on login -- see db/migrate/20261207160200_add_source_to_memberships.rb
  # for why the distinction matters (only "jit" memberships are ever auto-resynced/removed by
  # that class). "scim": granted by Scim::GroupsController from a SCIM Group's members -- its own
  # separate add/remove sync (Fase 5) only ever touches "scim" memberships, the same one-source-
  # one-owner rule, just for a second, independent provisioning channel.
  SOURCES = %w[manual jit scim].freeze

  belongs_to :user
  belongs_to :team

  validates :role, presence: true, inclusion: {in: ROLES}
  validates :source, presence: true, inclusion: {in: SOURCES}
  validates :user_id, uniqueness: {scope: :team_id}
end
