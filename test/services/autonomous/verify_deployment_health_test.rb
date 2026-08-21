require "test_helper"

class Autonomous::VerifyDeploymentHealthTest < ActiveSupport::TestCase
  FakeHttp = Struct.new(:response) do
    def request(_req) = response
  end

  def with_http(code)
    response = Net::HTTPResponse::CODE_TO_OBJ.fetch(code.to_s, Net::HTTPUnknownResponse).new("1.1", code.to_s, "")
    original_start = Net::HTTP.method(:start)
    Net::HTTP.define_singleton_method(:start) { |*, **, &block| block.call(FakeHttp.new(response)) }
    yield
  ensure
    Net::HTTP.define_singleton_method(:start, original_start)
  end

  test "is healthy on a 2xx response" do
    with_http(200) do
      assert Autonomous::VerifyDeploymentHealth.new(url: "https://app.onrender.com").call
    end
  end

  test "is healthy on a 3xx redirect" do
    with_http(302) do
      assert Autonomous::VerifyDeploymentHealth.new(url: "https://app.onrender.com").call
    end
  end

  test "is unhealthy on a 500 response" do
    with_http(500) do
      assert_not Autonomous::VerifyDeploymentHealth.new(url: "https://app.onrender.com").call
    end
  end

  test "is unhealthy when the host cannot be reached" do
    original_start = Net::HTTP.method(:start)
    Net::HTTP.define_singleton_method(:start) { |*, **| raise SocketError, "getaddrinfo failed" }

    assert_not Autonomous::VerifyDeploymentHealth.new(url: "https://this-host-does-not-resolve.invalid").call
  ensure
    Net::HTTP.define_singleton_method(:start, original_start)
  end
end
