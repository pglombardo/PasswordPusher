# frozen_string_literal: true

require "test_helper"

class ScimMetadataTest < ActionDispatch::IntegrationTest
  def scim_headers(token)
    {"Authorization" => "Bearer #{token}"}
  end

  def make_scim_ready!
    AuthenticationSetting.current.update!(scim_enabled: true)
    AuthenticationSetting.current.regenerate_scim_bearer_token!
  end

  test "ServiceProviderConfig, ResourceTypes and Schemas are reachable once SCIM is ready" do
    token = make_scim_ready!
    headers = scim_headers(token)

    get "/scim/v2/ServiceProviderConfig", headers: headers
    assert_response :success
    assert JSON.parse(response.body)["patch"]["supported"]

    get "/scim/v2/ResourceTypes", headers: headers
    assert_response :success
    assert_equal %w[User Group], JSON.parse(response.body)["Resources"].map { |r| r["id"] }

    get "/scim/v2/Schemas/#{CGI.escape("urn:ietf:params:scim:schemas:core:2.0:User")}", headers: headers
    assert_response :success
    assert_equal "urn:ietf:params:scim:schemas:core:2.0:User", JSON.parse(response.body)["id"]
  end

  test "discovery endpoints still require the bearer token, not just SCIM being enabled" do
    make_scim_ready!

    get "/scim/v2/ServiceProviderConfig"
    assert_response :unauthorized
  end
end
