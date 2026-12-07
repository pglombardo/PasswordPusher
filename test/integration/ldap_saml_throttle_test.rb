# frozen_string_literal: true

require "test_helper"

# SPEC-0001 §4.7 (Fase 4): same brute-force throttle budget as local login
# (test/integration/sign_in_throttle_test.rb), applied to the LDAP bind and SAML callback
# endpoints. Rack::Attack is Rack middleware, so these throttles fire on request shape alone --
# before the controller even runs -- regardless of whether LDAP/SAML is actually enabled.
class LdapSamlThrottleTest < ActionDispatch::IntegrationTest
  test "POST /users/auth/ldap is throttled by IP after five attempts" do
    5.times do
      post user_ldap_session_path, params: {username: "alice", password: "wrong"}
      assert_response :not_found # LDAP isn't enabled in this fixture setup
    end

    post user_ldap_session_path, params: {username: "alice", password: "wrong"}
    assert_response :too_many_requests
  end

  test "POST /users/auth/ldap is throttled by username even across rotating source IPs" do
    5.times do |i|
      post user_ldap_session_path, params: {username: "alice", password: "wrong"}, env: {"REMOTE_ADDR" => "203.0.113.#{10 + i}"}
      assert_response :not_found
    end

    post user_ldap_session_path, params: {username: "alice", password: "wrong"}, env: {"REMOTE_ADDR" => "203.0.113.99"}
    assert_response :too_many_requests
  end

  test "POST /users/auth/saml/callback is throttled by IP after ten attempts" do
    10.times do
      post user_saml_session_callback_path, params: {SAMLResponse: "whatever"}
      assert_response :not_found # SAML isn't ready in this fixture setup
    end

    post user_saml_session_callback_path, params: {SAMLResponse: "whatever"}
    assert_response :too_many_requests
  end
end
