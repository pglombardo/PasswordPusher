constraints(format: :html) do
  # File pushes redirects - with query string preservation
  get "/f/:url_token", to: redirect(path: "/p/%{url_token}", status: 301)
  get "/f/:url_token/r", to: redirect(path: "/p/%{url_token}/r", status: 301)
  get "/f/:url_token/passphrase", to: redirect(path: "/p/%{url_token}/passphrase", status: 301)

  # URL pushes redirects - with query string preservation
  get "/r/:url_token", to: redirect(path: "/p/%{url_token}", status: 301)
  get "/r/:url_token/r", to: redirect(path: "/p/%{url_token}/r", status: 301)
  get "/r/:url_token/passphrase", to: redirect(path: "/p/%{url_token}/passphrase", status: 301)

  resources :p, controller: :pushes, as: :pushes, except: %i[destroy] do
    get "preview", on: :member
    get "print_preview", on: :member
    get "passphrase", on: :member
    post "access", on: :member
    get "r", on: :member, as: "preliminary", action: "preliminary"
    delete "expire", on: :member
    get "audit", on: :member
    post "approve", on: :member
    post "reject", on: :member
    delete "delete_file", on: :member
    post "notify_emails", on: :member if Settings.notify_by_email.enabled != false
  end
end
