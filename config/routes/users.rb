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
