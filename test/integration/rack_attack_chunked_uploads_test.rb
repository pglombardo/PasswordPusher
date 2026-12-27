# frozen_string_literal: true

require "test_helper"

class RackAttackChunkedUploadsTest < ActiveSupport::TestCase
  test "skips the generic IP throttle for chunk PUTs only" do
    assert Rack::Attack.skip_ip_throttle?(req("/pfb/chunked_uploads/chunks"))
    assert Rack::Attack.skip_ip_throttle?(req("/assets/application.js"))
    assert Rack::Attack.skip_ip_throttle?(req("/up"))

    assert_not Rack::Attack.skip_ip_throttle?(req("/pfb/chunked_uploads"))
    assert_not Rack::Attack.skip_ip_throttle?(req("/pfb/chunked_uploads/complete"))
    assert_not Rack::Attack.skip_ip_throttle?(req("/pfb/chunked_uploads-chunks"))
    assert_not Rack::Attack.skip_ip_throttle?(req("/p/new"))
  end

  private

  def req(path)
    Rack::Request.new(Rack::MockRequest.env_for(path, method: "PUT"))
  end
end
