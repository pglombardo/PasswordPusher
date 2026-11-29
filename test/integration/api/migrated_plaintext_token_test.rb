# frozen_string_literal: true

require "test_helper"
require Rails.root.join("db/migrate/20261127120000_hash_user_authentication_tokens.rb")

# Isolated from Api::BaseControllerTest, which replaces fixture tokens in setup
# via User#authentication_token= and therefore never exercises a credential that
# went through the hashing migration from raw plaintext.
class MigratedPlaintextTokenTest < ActionDispatch::IntegrationTest
  # Old column is varchar(30); Devise.friendly_token is ~20 characters.
  ORIGINAL_TOKEN = "old-plaintext-token-ok"

  setup do
    @user = User.create!(
      email: "migrated-plaintext-#{SecureRandom.hex(8)}@example.com",
      password: "password12345",
      confirmed_at: Time.current
    )
    write_plaintext_token!(@user, ORIGINAL_TOKEN)
    run_migration_backfill!(@user)
    @user.reload
  end

  test "migrated plaintext token authenticates Bearer on create, active, preview, and expire" do
    assert_migrated_credential_unchanged

    url_token = create_push!(bearer_headers)
    assert_active_includes url_token, bearer_headers
    preview_push url_token, bearer_headers
    expire_push url_token, bearer_headers

    assert_migrated_credential_unchanged
  end

  test "migrated plaintext token authenticates X-User-Email/X-User-Token on create, active, preview, and expire" do
    assert_migrated_credential_unchanged

    url_token = create_push!(legacy_headers)
    assert_active_includes url_token, legacy_headers
    preview_push url_token, legacy_headers
    expire_push url_token, legacy_headers

    assert_migrated_credential_unchanged
  end

  test "wrong token is rejected after migration while the original still works" do
    get active_passwords_path(format: :json),
      headers: json_headers("Authorization" => "Bearer not-the-original-token")
    assert_response :unauthorized

    get active_passwords_path(format: :json), headers: bearer_headers
    assert_response :success

    post passwords_path(format: :json),
      params: {password: {payload: "should-not-create"}},
      headers: json_headers("X-User-Email" => @user.email, "X-User-Token" => "not-the-original-token")
    assert_response :unauthorized

    assert_migrated_credential_unchanged
  end

  test "user with no token before migration still has none and cannot authenticate" do
    bare = User.create!(
      email: "migrated-no-token-#{SecureRandom.hex(8)}@example.com",
      password: "password12345",
      confirmed_at: Time.current
    )
    assert_nil bare.read_attribute(:authentication_token)
    assert_nil bare.authentication_token_digest

    run_migration_backfill!(bare)
    bare.reload

    assert_not bare.has_authentication_token?
    assert_nil bare.read_attribute(:authentication_token)
    assert_nil bare.authentication_token_digest
    assert_not bare.authentication_token_legacy?
    assert_nil User.find_by_authentication_token("unused-legacy-token")

    get active_passwords_path(format: :json),
      headers: json_headers("Authorization" => "Bearer unused-legacy-token")
    assert_response :unauthorized

    get active_passwords_path(format: :json),
      headers: json_headers("X-User-Email" => bare.email, "X-User-Token" => "unused-legacy-token")
    assert_response :unauthorized

    get active_passwords_path(format: :json), headers: {"Accept" => "application/json"}
    assert_response :unauthorized
  end

  test "backfill is idempotent and does not regenerate the token" do
    digest = @user.authentication_token_digest

    run_migration_backfill!(@user)
    run_migration_backfill!(@user)
    @user.reload

    assert_equal digest, @user.authentication_token_digest
    assert_migrated_credential_unchanged

    get active_passwords_path(format: :json), headers: bearer_headers
    assert_response :success
    get active_passwords_path(format: :json), headers: legacy_headers
    assert_response :success
  end

  private

  def write_plaintext_token!(user, token)
    # Old schema stored the working credential in authentication_token.
    # Bypass User#authentication_token= (which hashes) and skip regeneration.
    User.unscoped.where(id: user.id).update_all(
      authentication_token: token,
      authentication_token_digest: nil,
      authentication_token_hint: nil,
      authentication_token_legacy: false
    )
    user.reload
    assert_equal token, user.read_attribute(:authentication_token)
    assert_nil user.authentication_token_digest
  end

  def run_migration_backfill!(user)
    HashUserAuthenticationTokens::UserToken.reset_column_information
    records = HashUserAuthenticationTokens::UserToken.unscoped
      .where("authentication_token IS NOT NULL AND authentication_token != ''")
      .where(id: user.id)
      .to_a
    Pwpush::AuthenticationTokenDigest.backfill!(records)
  end

  def expected_digest
    OpenSSL::Digest::SHA256.hexdigest(ORIGINAL_TOKEN)
  end

  def assert_migrated_credential_unchanged
    @user.reload
    assert_nil @user.read_attribute(:authentication_token)
    assert_equal expected_digest, @user.authentication_token_digest
    assert_equal expected_digest, User.digest_authentication_token(ORIGINAL_TOKEN)
    assert_nil @user.authentication_token_hint
    assert @user.authentication_token_legacy?
    assert_equal @user, User.find_by_authentication_token(ORIGINAL_TOKEN)
    assert_nil User.find_by(authentication_token: ORIGINAL_TOKEN)
  end

  def json_headers(extra = {})
    {"Accept" => "application/json"}.merge(extra)
  end

  def bearer_headers
    json_headers("Authorization" => "Bearer #{ORIGINAL_TOKEN}")
  end

  def legacy_headers
    json_headers("X-User-Email" => @user.email, "X-User-Token" => ORIGINAL_TOKEN)
  end

  def create_push!(headers)
    post passwords_path(format: :json),
      params: {password: {payload: "migrated-secret", deletable_by_viewer: false, name: "migrated-push"}},
      headers: headers,
      as: :json
    assert_response :success

    body = JSON.parse(@response.body)
    url_token = body["url_token"]
    assert url_token.present?

    push = Push.find_by!(url_token: url_token)
    assert_equal @user.id, push.user_id
    assert_equal false, push.deletable_by_viewer

    url_token
  end

  def assert_active_includes(url_token, headers)
    get active_passwords_path(format: :json), headers: headers
    assert_response :success

    tokens = JSON.parse(@response.body).map { |row| row["url_token"] }
    assert_includes tokens, url_token
  end

  def preview_push(url_token, headers)
    get preview_password_path(url_token, format: :json), headers: headers
    assert_response :success
    assert_includes JSON.parse(@response.body)["url"], url_token
  end

  def expire_push(url_token, headers)
    delete password_path(url_token, format: :json), headers: headers
    assert_response :success

    body = JSON.parse(@response.body)
    assert_equal true, body["expired"]
    assert_equal true, body["deleted"]
    assert Push.find_by!(url_token: url_token).expired?
  end
end
