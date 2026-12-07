# frozen_string_literal: true

# Fase 5: the three discovery endpoints the SCIM 2.0 spec requires a server to expose. Real-world
# SCIM clients (Okta, Azure AD) fetch ServiceProviderConfig during setup/connection-test before
# they ever call /Users -- a server that 404s it fails the IdP's own validation step, even if
# /Users itself works fine. Static/minimal is enough: they're metadata about what this server
# supports, not something that varies per deployment, so nothing here reads AuthenticationSetting.
module Scim
  class MetadataController < Scim::BaseController
    # Discovery endpoints are themselves bearer-authenticated, same as every other /scim/v2/*
    # path -- RFC 7644 doesn't require them to be public, and leaving them open would let an
    # unauthenticated caller fingerprint that SCIM is enabled at all.

    def service_provider_config
      render_scim({
        schemas: ["urn:ietf:params:scim:schemas:core:2.0:ServiceProviderConfig"],
        patch: {supported: true},
        bulk: {supported: false, maxOperations: 0, maxPayloadSize: 0},
        filter: {supported: true, maxResults: 100},
        changePassword: {supported: false},
        sort: {supported: false},
        etag: {supported: false},
        authenticationSchemes: [
          {
            type: "oauthbearertoken",
            name: "OAuth Bearer Token",
            description: "Authentication scheme using a single static bearer token",
            specUri: "https://www.rfc-editor.org/rfc/rfc6750",
            primary: true
          }
        ]
      })
    end

    def resource_types
      render_scim_list([user_resource_type, group_resource_type], total: 2)
    end

    def resource_type
      resource = {"User" => user_resource_type, "Group" => group_resource_type}[params[:id]]
      return render_scim_error(status: 404, detail: "Resource type not found") unless resource

      render_scim(resource)
    end

    def schemas
      render_scim_list([user_schema, group_schema], total: 2)
    end

    def schema
      resource = {
        "urn:ietf:params:scim:schemas:core:2.0:User" => user_schema,
        "urn:ietf:params:scim:schemas:core:2.0:Group" => group_schema
      }[params[:id]]
      return render_scim_error(status: 404, detail: "Schema not found") unless resource

      render_scim(resource)
    end

    private

    def user_resource_type
      {
        schemas: ["urn:ietf:params:scim:schemas:core:2.0:ResourceType"],
        id: "User",
        name: "User",
        endpoint: "/Users",
        schema: "urn:ietf:params:scim:schemas:core:2.0:User"
      }
    end

    def group_resource_type
      {
        schemas: ["urn:ietf:params:scim:schemas:core:2.0:ResourceType"],
        id: "Group",
        name: "Group",
        endpoint: "/Groups",
        schema: "urn:ietf:params:scim:schemas:core:2.0:Group"
      }
    end

    def user_schema
      {
        id: "urn:ietf:params:scim:schemas:core:2.0:User",
        name: "User",
        attributes: [
          {name: "userName", type: "string", required: true, uniqueness: "server"},
          {name: "emails", type: "complex", multiValued: true},
          {name: "active", type: "boolean"}
        ]
      }
    end

    def group_schema
      {
        id: "urn:ietf:params:scim:schemas:core:2.0:Group",
        name: "Group",
        attributes: [
          {name: "displayName", type: "string", required: true},
          {name: "members", type: "complex", multiValued: true}
        ]
      }
    end
  end
end
