# Self-service area for a regular signed-in user: /teams lists the teams they belong to;
# /teams/:id shows that team's pushes (scoped by PushPolicy::Scope: own pushes always, the whole
# team's if they admin/audit it) and, for a team-scoped admin, member management -- previously
# only possible via `rails console` (TeamPolicy#manage_members?). See TeamsController and
# TeamMembershipsController.
resources :teams, only: [:index, :show] do
  resources :memberships, only: [:create, :update, :destroy], controller: "team_memberships"
end
