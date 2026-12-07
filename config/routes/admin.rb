authenticated :user, lambda { |u| u.admin? } do
  get "/admin", to: "admin#index", as: :admin_root

  namespace :admin do
    resources :users, only: [:index, :destroy] do
      member do
        patch :promote
        patch :revoke
      end
    end

    resources :teams do
      resources :group_mappings, except: [:show]
      resource :push_policy, only: [:edit, :update]
    end

    resources :canaries, only: [:index, :new, :create, :destroy]
    resources :security_alerts, only: [:index] do
      post :resolve, on: :member
    end

    resources :saml_identity_providers, except: [:show] do
      post :fetch_metadata, on: :member
    end

    resource :authentication, only: [:edit, :update], controller: "authentication" do
      post :test_ldap_bind
      post :fetch_saml_metadata
      post :fetch_oidc_discovery
      post :regenerate_scim_bearer_token
      post :revoke_scim_bearer_token
    end

    resource :custom_css, only: [:edit, :update], controller: "custom_css"
    resource :release_check, only: [:create], controller: "release_checks" do
      post :dismiss
    end
  end

  mount MissionControl::Jobs::Engine, at: "/admin/jobs" if defined?(::MissionControl::Jobs::Engine)
end
