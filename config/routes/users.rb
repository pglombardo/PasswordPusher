allowed_reg_routes = if Settings.disable_signups
  %i[edit update destroy]
else
  %i[new create edit update destroy]
end

devise_for :users, skip: :registrations, format: false, controllers: {
  sessions: "users/sessions",
  passwords: "users/passwords",
  unlocks: "users/unlocks",
  confirmations: "users/confirmations",
  registrations: "users/registrations"
}

devise_scope :user do
  get "first_run", to: "users/first_runs#new", as: :first_run
  post "first_run", to: "users/first_runs#create"

  # SPEC-0001 §4.4: LDAP login, a plain controller action (not an OmniAuth strategy -- see
  # lib/pwpush/identity/ldap_authenticator.rb) that feeds the same JitProvisioner SAML will use.
  post "users/auth/ldap", to: "users/ldap_sessions#create", as: :user_ldap_session

  # SPEC-0001 §4.5: SAML login -- same "plain controller, not omniauth-saml" reasoning, see
  # lib/pwpush/identity/saml_authenticator.rb.
  get "users/auth/saml", to: "users/saml_sessions#new", as: :user_saml_session
  post "users/auth/saml/callback", to: "users/saml_sessions#create", as: :user_saml_session_callback

  # Fase 5: generic OIDC login -- same "plain controller, not omniauth" reasoning, see
  # lib/pwpush/identity/oidc_authenticator.rb. GET callback (not POST, unlike SAML's
  # form-POST ACS binding): the OIDC Authorization Code flow returns code/state via a plain
  # redirect with query params.
  get "users/auth/oidc", to: "users/oidc_sessions#new", as: :user_oidc_session
  get "users/auth/oidc/callback", to: "users/oidc_sessions#create", as: :user_oidc_session_callback

  # Fase 5: SAML Single Logout (SLO). SP-initiated SLO itself piggybacks on the existing
  # destroy_user_session_path (DELETE /users/sign_out, overridden in Users::SessionsController) --
  # this route only handles what comes back from the IdP: either its reply to that LogoutRequest,
  # or (via the same endpoint, since IdPs are only ever given one SLO URL to call) an unsolicited
  # IdP-initiated LogoutRequest. See Users::SamlSessionsController#slo_callback for which is which.
  match "users/auth/saml/slo/callback", to: "users/saml_sessions#slo_callback", as: :user_saml_slo_callback, via: [:get, :post]

  # Fase 5: Multi-IdP. Additional SAML providers, each identified by SamlIdentityProvider#slug --
  # kept as entirely separate routes/controller from the singleton users/saml_sessions routes
  # above, not a `:slug` param grafted onto those, so the already-validated/pentested singleton
  # SAML path (Fase 3/4/5) stays completely untouched. See
  # Users::SamlIdentityProviderSessionsController.
  # Rails routing constraints reject \A/\z anchors (it already anchors the segment match itself)
  # -- SamlIdentityProvider::SLUG_FORMAT has them for ActiveRecord validation, so strip them here.
  slug_constraint = {slug: /[a-z0-9]+(-[a-z0-9]+)*/}
  get "users/auth/saml/providers/:slug", to: "users/saml_identity_provider_sessions#new",
    as: :user_saml_provider_session, constraints: slug_constraint
  post "users/auth/saml/providers/:slug/callback", to: "users/saml_identity_provider_sessions#create",
    as: :user_saml_provider_session_callback, constraints: slug_constraint
  match "users/auth/saml/providers/:slug/slo/callback", to: "users/saml_identity_provider_sessions#slo_callback",
    as: :user_saml_provider_slo_callback, via: [:get, :post], constraints: slug_constraint

  namespace :user, module: :users do
    resource :two_factor, only: %i[show create destroy], controller: :two_factor do
      get :backup_codes
      get :verify
    end
  end

  resource :registration,
    only: allowed_reg_routes,
    path: "users",
    path_names: {new: "sign_up"},
    controller: "users/registrations",
    as: :user_registration do
      get :cancel
      get :token
      delete :token, action: :regen_token
    end
end
