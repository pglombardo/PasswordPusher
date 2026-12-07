# Password Pusher's documented reverse proxies set X-Forwarded-* headers.
# Ignore client-supplied Forwarded headers so they cannot select the IP used
# for audit logs and Rack::Attack throttles.
Rack::Request.forwarded_priority = [:x_forwarded]

if defined? Rack::Attack
  class Rack::Attack
    # rack-attack helps you protect your Rails application from bad clients.
    # You can use it to allow, block, and throttle requests.
    # See https://github.com/rack/rack-attack for more details

    # By default, rack-attack is enabled for all environments
    # Rack::Attack.enabled = Rails.env.production?

    ### Cache

    # rack-attack uses the Rails.cache for storing throttling, allow2ban, and fail2ban filtering.
    # They recommend using a separate Redis database to prevent an attack from taking down your main Redis database

    # Use the memory store for faster tests
    if Rails.env.test?
      Rack::Attack.cache.store = ActiveSupport::Cache::MemoryStore.new
    elsif Rails.env.production?
      # Use a separate file cache store for Rack::Attack with shorter expiration
      Rack::Attack.cache.store = ActiveSupport::Cache::FileStore.new(
        Rails.root.join("tmp", "rack_attack_cache"),
        expires_in: 2.hours,           # Shorter expiration for rate limiting data
        race_condition_ttl: 10.seconds,
        compress: true,
        compress_threshold: 1.kilobyte
      )
    end

    # Return a Retry-After header for throttled requests
    Rack::Attack.throttled_response_retry_after_header = true

    ### Throttle Spammy Clients

    # If any single client IP is making tons of requests, then they're
    # probably malicious or a poorly-configured scraper. Either way, they
    # don't deserve to hog all of the app server's CPU. Cut them off!

    unless Rails.env.test?
      # Throttle all requests by IP
      #
      if Settings.throttling&.minute.present?
        throttle("req/minute/ip", limit: Settings.throttling.minute, period: 1.minute) do |req|
          req.ip unless req.path.start_with?("/assets") || req.path == "/up"
        end
      end

      # Throttle API requests by IP address
      #
      if Settings.throttling&.second.present?
        throttle("req/second/ip", limit: Settings.throttling.second, period: 1.second) do |req|
          req.ip unless req.path == "/up"
        end
      end
    end

    ### Prevent Brute-Force Login Attacks

    # The most common brute-force login attack is a brute-force password
    # attack where an attacker simply tries a large number of emails and
    # passwords to see if any credentials match.
    #
    # Another common method of attack is to use a swarm of computers with
    # different IPs to try brute-forcing a password for a specific account.

    # Throttle POST requests to /users/sign_in by IP address
    #
    throttle("logins/ip", limit: 5, period: 20.seconds) do |req|
      if req.path == "/users/sign_in" && req.post?
        req.ip
      end
    end

    # Throttle POST requests to /users/sign_in by email param
    #
    # Note: This creates a problem where a malicious user could intentionally
    # throttle logins for another user and force their login requests to be
    # denied, but that's not very common and shouldn't happen to you. (Knock
    # on wood!)
    #
    throttle("logins/email", limit: 5, period: 20.seconds) do |req|
      if req.path == "/users/sign_in" && req.post?
        # Normalize the email, using the same logic as your authentication process, to
        # protect against rate limit bypasses. Return the normalized email if present, nil otherwise.
        user_params = req.params["user"]
        email = user_params["email"] if user_params.is_a?(Hash)
        email.to_s.downcase.gsub(/\s+/, "").presence
      end
    end

    # SPEC-0001 §4.7 (Fase 4): same brute-force budget for LDAP bind attempts as local login.
    #
    throttle("ldap-logins/ip", limit: 5, period: 20.seconds) do |req|
      req.ip if req.path == "/users/auth/ldap" && req.post?
    end

    throttle("ldap-logins/username", limit: 5, period: 20.seconds) do |req|
      if req.path == "/users/auth/ldap" && req.post?
        req.params["username"].to_s.downcase.strip.presence
      end
    end

    # SPEC-0001 §4.7 (Fase 4): throttle the SAML ACS endpoint by IP only -- unlike the email/
    # username params above, SAMLResponse isn't a trustworthy identity until
    # Pwpush::Identity::SamlAuthenticator validates its signature, so there's no safe
    # pre-validation identity to key a second throttle on.
    #
    throttle("saml-callback/ip", limit: 10, period: 20.seconds) do |req|
      req.ip if req.path == "/users/auth/saml/callback" && req.post?
    end
  end
end
