module Admin
  class TeamsController < ::AdminController
    before_action :set_team, only: [:edit, :update, :destroy]

    def index
      @teams = Team.left_joins(:memberships).group("teams.id").order(:name).select("teams.*, COUNT(memberships.id) AS members_count")
    end

    def new
      @team = Team.new
    end

    def create
      @team = Team.new(team_params)

      if @team.save
        redirect_to admin_teams_path, notice: "#{@team.name} has been created."
      else
        render :new, status: :unprocessable_entity
      end
    end

    def edit
    end

    def update
      if @team.update(team_params)
        redirect_to admin_teams_path, notice: "#{@team.name} has been updated."
      else
        render :edit, status: :unprocessable_entity
      end
    end

    def destroy
      team_name = @team.name

      if @team.destroy
        redirect_to admin_teams_path, notice: "#{team_name} has been deleted."
      else
        error_message = @team.errors.full_messages.to_sentence.presence || "Unknown error"
        redirect_to admin_teams_path, alert: "Failed to delete #{team_name}: #{error_message}"
      end
    end

    private

    def set_team
      @team = Team.find(params[:id])
    end

    def team_params
      params.require(:team).permit(:name, :slug)
    end
  end
end
