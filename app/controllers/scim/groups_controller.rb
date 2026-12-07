# frozen_string_literal: true

# Fase 5: SCIM Group provisioning. Maps onto Team, with membership tracked through Membership
# rows whose source is "scim" (see Membership::SOURCES) -- this controller only ever creates,
# lists or removes "scim"-sourced memberships for a Team, the same one-source-one-owner
# separation Pwpush::Identity::GroupMappingResolver already keeps for "jit" ones. A "manual"
# membership an admin granted by hand, or a "jit" one from an LDAP/SAML/OIDC login's group
# mapping, is invisible to this controller's own view of a Team's members and is never touched
# by it.
module Scim
  class GroupsController < Scim::BaseController
    def index
      scope = Team.order(:id)
      if (filter = parse_filter)
        scope = scope.where(name: filter)
      end

      total = scope.count
      page = scope.offset(start_index - 1).limit(requested_count)
      render_scim_list(page.map { |team| group_representation(team) }, total: total)
    end

    def show
      team = Team.find(params[:id])
      render_scim(group_representation(team))
    end

    def create
      display_name = group_params[:displayName].to_s.strip
      return render_scim_error(status: 400, detail: "displayName is required") if display_name.blank?

      team = Team.create!(name: display_name, slug: unique_slug_for(display_name))
      sync_members!(team, member_ids_from(group_params[:members]))
      log_scim_event("membership_sync", detail: "group created via SCIM", user: nil)
      render_scim(group_representation(team), status: :created)
    end

    def update
      team = Team.find(params[:id])

      if request.patch?
        apply_patch_operations!(team, params[:Operations] || [])
      else
        team.update!(name: group_params[:displayName]) if group_params[:displayName].present?
        sync_members!(team, member_ids_from(group_params[:members])) if group_params.key?(:members)
      end

      render_scim(group_representation(team))
    end

    # Same reasoning as Scim::UsersController#destroy: removing the Team itself would cascade
    # (has_many :memberships/:group_mappings, dependent: :destroy) and nullify every push that
    # team owns, a bigger blast radius than "this group no longer has these SCIM members."
    def destroy
      team = Team.find(params[:id])
      Membership.where(team: team, source: "scim").delete_all
      log_scim_event("membership_sync", detail: "group's SCIM memberships cleared via DELETE", user: nil)
      head :no_content
    end

    private

    def group_params
      params.permit(:displayName, members: [:value, :display])
    end

    def member_ids_from(members)
      Array(members).map { |m| (m[:value] || m["value"]).to_s }.reject(&:blank?)
    end

    def apply_patch_operations!(team, operations)
      Array(operations).each do |operation|
        op = (operation[:op] || operation["op"]).to_s.downcase
        path = (operation[:path] || operation["path"]).to_s
        value = operation.key?(:value) ? operation[:value] : operation["value"]
        next unless path == "members"

        ids = member_ids_from(value)
        case op
        when "add" then add_members!(team, ids)
        when "remove" then remove_members!(team, ids)
        when "replace" then sync_members!(team, ids)
        end
      end
    end

    def sync_members!(team, user_ids)
      current = Membership.where(team: team, source: "scim").pluck(:user_id).map(&:to_s)
      add_members!(team, user_ids - current)
      remove_members!(team, current - user_ids)
    end

    def add_members!(team, user_ids)
      User.where(id: user_ids).find_each do |user|
        next if Membership.exists?(team: team, user: user)

        Membership.create!(team: team, user: user, role: "member", source: "scim")
      end
    end

    def remove_members!(team, user_ids)
      Membership.where(team: team, user_id: user_ids, source: "scim").destroy_all
    end

    def unique_slug_for(display_name)
      base = display_name.downcase.gsub(/[^a-z0-9]+/, "-").gsub(/\A-+|-+\z/, "")
      base = "group" if base.blank?
      return base unless Team.exists?(slug: base)

      loop do
        candidate = "#{base}-#{SecureRandom.hex(3)}"
        return candidate unless Team.exists?(slug: candidate)
      end
    end

    def parse_filter
      filter = params[:filter].to_s
      match = filter.match(/displayName\s+eq\s+"([^"]*)"/i)
      match && match[1]
    end

    def group_representation(team)
      members = Membership.where(team: team, source: "scim").includes(:user).map do |membership|
        {value: membership.user_id.to_s, display: membership.user.email}
      end

      {
        schemas: ["urn:ietf:params:scim:schemas:core:2.0:Group"],
        id: team.id.to_s,
        displayName: team.name,
        members: members,
        meta: {
          resourceType: "Group",
          created: team.created_at.iso8601,
          lastModified: team.updated_at.iso8601,
          location: scim_group_url(team)
        }
      }
    end
  end
end
