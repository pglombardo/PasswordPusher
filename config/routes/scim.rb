# frozen_string_literal: true

# Fase 5: SCIM 2.0 provisioning (RFC 7643/7644). Capitalized Users/Groups/ServiceProviderConfig
# path segments, not Rails-conventional lowercase, because that's the literal path every real
# SCIM client (Okta, Azure AD, Authentik) is hardcoded to request -- this isn't a REST API we get
# to design, it's a spec-mandated URL shape. See Scim::BaseController for the bearer-token auth
# every one of these goes through.
get "scim/v2/ServiceProviderConfig", to: "scim/metadata#service_provider_config"
get "scim/v2/ResourceTypes", to: "scim/metadata#resource_types"
get "scim/v2/ResourceTypes/:id", to: "scim/metadata#resource_type"
get "scim/v2/Schemas", to: "scim/metadata#schemas"
# constraints: schema ids are URNs like "urn:ietf:params:scim:schemas:core:2.0:User": Rails'
# default dynamic-segment regex excludes "." (reserved for the implicit "(.:format)" every route
# gets), which would otherwise truncate this id right before ".0:User". format: false alone
# doesn't widen that regex -- it only drops the optional format suffix -- so the segment needs
# its own explicit constraint too.
get "scim/v2/Schemas/:id", to: "scim/metadata#schema", format: false, constraints: {id: /.+/}

get "scim/v2/Users", to: "scim/users#index", as: :scim_users
post "scim/v2/Users", to: "scim/users#create"
get "scim/v2/Users/:id", to: "scim/users#show", as: :scim_user
put "scim/v2/Users/:id", to: "scim/users#update"
patch "scim/v2/Users/:id", to: "scim/users#update"
delete "scim/v2/Users/:id", to: "scim/users#destroy"

get "scim/v2/Groups", to: "scim/groups#index", as: :scim_groups
post "scim/v2/Groups", to: "scim/groups#create"
get "scim/v2/Groups/:id", to: "scim/groups#show", as: :scim_group
put "scim/v2/Groups/:id", to: "scim/groups#update"
patch "scim/v2/Groups/:id", to: "scim/groups#update"
delete "scim/v2/Groups/:id", to: "scim/groups#destroy"
