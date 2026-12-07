# frozen_string_literal: true

module Pwpush
  module Identity
    # Resolves a user's current external group names (from LDAP memberOf / a SAML groups
    # assertion) into Team memberships, per SPEC-0001 §3.4.
    #
    # Only ever touches memberships with source: "jit" (see Membership::SOURCES and
    # db/migrate/20261207160200_add_source_to_memberships.rb) -- a manually-granted membership to
    # a team outside any group_mapping is never created, changed or removed by this class, even
    # if the same user also logs in via LDAP/SAML.
    class GroupMappingResolver
      def self.sync!(user:, groups:)
        new(user: user, groups: groups).sync!
      end

      def initialize(user:, groups:)
        @user = user
        @groups = Array(groups)
      end

      # Returns true if anything changed (a membership was created, updated or removed).
      def sync!
        desired = resolve_desired_memberships
        changed = false

        ActiveRecord::Base.transaction do
          # #reload, not a plain read: `user` is caller-supplied and may be the very same object
          # a previous #sync! call already loaded `memberships` on, whose association cache would
          # otherwise still show the pre-sync state and make this call re-create (and fail
          # uniqueness on) a membership the previous call already created.
          existing = user.memberships.reload.index_by(&:team_id)

          desired.each do |team_id, role|
            membership = existing[team_id]

            if membership.nil?
              Membership.create!(user: user, team_id: team_id, role: role, source: "jit")
              changed = true
            elsif membership.source == "jit" && membership.role != role
              membership.update!(role: role)
              changed = true
            end
          end

          stale_team_ids = existing.values.select { |m| m.source == "jit" }.map(&:team_id) - desired.keys
          if stale_team_ids.any?
            user.memberships.where(team_id: stale_team_ids, source: "jit").destroy_all
            changed = true
          end
        end

        changed
      end

      private

      attr_reader :user, :groups

      # {team_id => role}. A group with a mapping always wins; with none at all, the user falls
      # back to the Default team as a plain member (SPEC-0001 §3.4 point 3).
      def resolve_desired_memberships
        mappings = GroupMapping.where(external_group: groups)

        if mappings.any?
          mappings.each_with_object({}) { |mapping, result| result[mapping.team_id] = mapping.role }
        elsif (default_team = Team.default)
          {default_team.id => "member"}
        else
          {}
        end
      end
    end
  end
end
