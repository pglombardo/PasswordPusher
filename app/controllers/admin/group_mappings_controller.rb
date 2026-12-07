# frozen_string_literal: true

module Admin
  # SPEC-0001 §3.3/§4.2: lets an instance admin/owner map an external LDAP/SAML/OIDC group to a
  # Team + role, without needing `rails console` access -- previously the only way to create a
  # GroupMapping (see docs/sso.md). Consumed by Pwpush::Identity::GroupMappingResolver on every
  # login, same as a console-created row would be.
  class GroupMappingsController < ::AdminController
    include LogTeamEvents

    before_action :set_team
    before_action :set_group_mapping, only: [:edit, :update, :destroy]

    def index
      @group_mappings = @team.group_mappings.order(:external_group)
    end

    def new
      @group_mapping = @team.group_mappings.new
    end

    def create
      @group_mapping = @team.group_mappings.new(group_mapping_params)

      if @group_mapping.save
        log_team_event(@team, :group_mapping_created, "#{@group_mapping.external_group} -> #{@group_mapping.role}")
        redirect_to admin_team_group_mappings_path(@team), notice: "#{@group_mapping.external_group} has been mapped to #{@team.name}."
      else
        render :new, status: :unprocessable_entity
      end
    end

    def edit
    end

    def update
      if @group_mapping.update(group_mapping_params)
        log_team_event(@team, :group_mapping_updated, "#{@group_mapping.external_group} -> #{@group_mapping.role}")
        redirect_to admin_team_group_mappings_path(@team), notice: "#{@group_mapping.external_group} has been updated."
      else
        render :edit, status: :unprocessable_entity
      end
    end

    def destroy
      external_group = @group_mapping.external_group

      if @group_mapping.destroy
        log_team_event(@team, :group_mapping_destroyed, external_group)
        redirect_to admin_team_group_mappings_path(@team), notice: "#{external_group} is no longer mapped to #{@team.name}."
      else
        error_message = @group_mapping.errors.full_messages.to_sentence.presence || "Unknown error"
        redirect_to admin_team_group_mappings_path(@team), alert: "Failed to remove #{external_group}: #{error_message}"
      end
    end

    private

    def set_team
      @team = Team.find(params[:team_id])
    end

    def set_group_mapping
      @group_mapping = @team.group_mappings.find(params[:id])
    end

    def group_mapping_params
      params.require(:group_mapping).permit(:external_group, :role)
    end
  end
end
