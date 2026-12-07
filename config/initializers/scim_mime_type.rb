# frozen_string_literal: true

# Fase 5: SCIM 2.0 (RFC 7644 §3.1) requires clients to send `Content-Type: application/scim+json`
# on every request body, not `application/json` -- and real connectors (Okta, Azure AD) do send
# exactly that. Without this, Rails has no registered parser for that MIME type, so it never
# populates `params` from the request body at all: every POST/PATCH/PUT to Scim::UsersController/
# Scim::GroupsController would silently see blank params and reject everything as missing
# required fields, even though the client sent a perfectly well-formed SCIM payload.
Mime::Type.register "application/scim+json", :scim_json

ActionDispatch::Request.parameter_parsers[:scim_json] = ->(raw_post) do
  data = ActiveSupport::JSON.decode(raw_post)
  data.is_a?(Hash) ? data : {"_json" => data}
end
