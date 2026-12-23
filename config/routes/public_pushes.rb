# File pushes redirects - with query string preservation
get "/f/:url_token", to: redirect(path: "/p/%{url_token}", status: 301)
get "/f/:url_token/r", to: redirect(path: "/p/%{url_token}/r", status: 301)
get "/f/:url_token/passphrase", to: redirect(path: "/p/%{url_token}/passphrase", status: 301)
get "/f/:url_token/email_challenge", to: redirect(path: "/p/%{url_token}/email_challenge", status: 301)
get "/f/:url_token/email_otp", to: redirect(path: "/p/%{url_token}/email_otp", status: 301)

# URL pushes redirects - with query string preservation
get "/r/:url_token", to: redirect(path: "/p/%{url_token}", status: 301)
get "/r/:url_token/r", to: redirect(path: "/p/%{url_token}/r", status: 301)
get "/r/:url_token/passphrase", to: redirect(path: "/p/%{url_token}/passphrase", status: 301)
get "/r/:url_token/email_challenge", to: redirect(path: "/p/%{url_token}/email_challenge", status: 301)
get "/r/:url_token/email_otp", to: redirect(path: "/p/%{url_token}/email_otp", status: 301)

resources :p, controller: :pushes, as: :pushes, except: %i[edit update new create destroy] do
  get "passphrase", on: :member
  post "access", on: :member
  get "email_challenge", on: :member
  post "email_challenge", on: :member, action: :create_email_challenge
  get "email_otp", on: :member
  post "email_otp", on: :member, action: :verify_email_otp
  get "r", on: :member, as: "preliminary", action: "preliminary"
  delete "expire", on: :member
end
