# frozen_string_literal: true

require "test_helper"

class RackAttackChunkedUploadsTest < ActiveSupport::TestCase
  test "per-minute IP throttle still skips /assets; per-second does not" do
    assets = req("/assets/application.js")

    assert Rack::Attack.skip_minute_ip_throttle?(assets)
    assert_not Rack::Attack.skip_ip_throttle?(assets)
  end

  test "skips both IP throttles for /up" do
    health = req("/up")

    assert Rack::Attack.skip_minute_ip_throttle?(health)
    assert Rack::Attack.skip_ip_throttle?(health)
  end

  test "registers a dedicated throttle for authenticated chunk PUTs" do
    throttle = Rack::Attack.throttles["chunked/chunks/ip"]

    assert throttle
    assert_equal Pwpush::Chunked::CHUNK_PUTS_PER_MINUTE, throttle.limit
  end

  test "skips both IP throttles for authenticated chunk PUTs only" do
    authed = req("/pfb/chunked_uploads/chunks", warden_user: true)

    assert Rack::Attack.skip_ip_throttle?(authed)
    assert Rack::Attack.skip_minute_ip_throttle?(authed)
  end

  test "does not skip IP throttles for unauthenticated chunk PUTs" do
    anon = req("/pfb/chunked_uploads/chunks")
    cookie_only = req("/pfb/chunked_uploads/chunks", session_cookie: true)
    stale = req("/pfb/chunked_uploads/chunks", stale_warden: true)

    assert_not Rack::Attack.skip_ip_throttle?(anon)
    assert_not Rack::Attack.skip_minute_ip_throttle?(anon)
    assert_not Rack::Attack.skip_ip_throttle?(cookie_only)
    assert_not Rack::Attack.authenticated_chunk_put?(stale)
    assert_not Rack::Attack.skip_ip_throttle?(stale)
  end

  test "does not skip IP throttles when chunked uploads are unavailable" do
    authed = req("/pfb/chunked_uploads/chunks", warden_user: true)
    Pwpush::Chunked.stub(:available?, false) do
      assert_not Rack::Attack.authenticated_chunk_put?(authed)
      assert_not Rack::Attack.skip_ip_throttle?(authed)
    end
  end

  test "does not skip IP throttles for non-PUT or non-chunk chunked-upload paths" do
    assert_not Rack::Attack.skip_ip_throttle?(req("/pfb/chunked_uploads/chunks", method: "POST", warden_user: true))
    assert_not Rack::Attack.skip_ip_throttle?(req("/pfb/chunked_uploads", warden_user: true))
    assert_not Rack::Attack.skip_ip_throttle?(req("/pfb/chunked_uploads/complete", warden_user: true))
    assert_not Rack::Attack.skip_ip_throttle?(req("/pfb/chunked_uploads-chunks", warden_user: true))
    assert_not Rack::Attack.skip_ip_throttle?(req("/p/new"))
  end

  private

  def req(path, method: "PUT", warden_user: false, session_cookie: false, stale_warden: false)
    env = Rack::MockRequest.env_for(path, method: method)
    env["rack.session"] = {}
    if warden_user
      env["rack.session"]["warden.user.user.key"] = [[1], "salt"]
      env["warden"] = FakeWarden.new(true)
    elsif stale_warden
      env["rack.session"]["warden.user.user.key"] = [[1], "salt"]
      env["warden"] = FakeWarden.new(false)
    elsif session_cookie
      env["HTTP_COOKIE"] = "_PasswordPusher_session=anonymous"
    end
    Rack::Request.new(env)
  end

  class FakeWarden
    def initialize(authenticated)
      @authenticated = authenticated
    end

    def authenticated?(*)
      @authenticated
    end
  end
end
