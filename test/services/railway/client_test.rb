require "test_helper"

class Railway::ClientTest < ActiveSupport::TestCase
  FakeHttp = Struct.new(:response, :sent_request) do
    def request(req)
      self.sent_request = req
      response
    end
  end

  FakeConfig = Struct.new(:client_id, :client_secret, :redirect_uri, keyword_init: true)

  def stub_config(overrides = {})
    defaults = { client_id: "client-1", client_secret: "secret-1", redirect_uri: "https://deliverabl.io/railway/callback" }
    FakeConfig.new(**defaults.merge(overrides))
  end

  def with_http(status:, body:)
    response = { 200 => Net::HTTPOK, 401 => Net::HTTPUnauthorized }.fetch(status).new("1.1", status.to_s, "")
    response.instance_variable_set(:@read, true)
    response.instance_variable_set(:@body, JSON.generate(body))
    http = FakeHttp.new(response)
    original_start = Net::HTTP.method(:start)
    Net::HTTP.define_singleton_method(:start) { |*, **, &block| block.call(http) }
    yield http
  ensure
    Net::HTTP.define_singleton_method(:start, original_start)
  end

  test "raises ConfigurationError when the OAuth app is not configured" do
    client = Railway::Client.new(config: stub_config(client_id: nil))

    assert_raises(Railway::Client::ConfigurationError) { client.exchange_code("abc") }
  end

  test "builds an authorization url requesting offline_access and the consent prompt" do
    url = Railway::Client.new(config: stub_config).authorization_url(state: "xyz")

    assert_includes url, "https://backboard.railway.com/oauth/auth?"
    assert_includes url, "response_type=code"
    assert_includes url, "client_id=client-1"
    assert_includes url, "state=xyz"
    assert_includes url, "prompt=consent"
    assert_includes url, "offline_access"
  end

  test "exchange_code posts to the token endpoint with basic auth and the authorization_code grant" do
    with_http(status: 200, body: { "access_token" => "tok", "id_token" => "jwt" }) do |http|
      result = Railway::Client.new(config: stub_config).exchange_code("auth-code-1")

      assert_equal "tok", result["access_token"]
      assert_equal "authorization_code", URI.decode_www_form(http.sent_request.body).to_h.fetch("grant_type")
      assert_equal "auth-code-1", URI.decode_www_form(http.sent_request.body).to_h.fetch("code")
      assert_equal "Basic #{Base64.strict_encode64('client-1:secret-1')}", http.sent_request["Authorization"]
    end
  end

  test "refresh_access_token posts the refresh_token grant" do
    with_http(status: 200, body: { "access_token" => "new-tok" }) do |http|
      Railway::Client.new(config: stub_config).refresh_access_token("refresh-1")

      assert_equal "refresh_token", URI.decode_www_form(http.sent_request.body).to_h.fetch("grant_type")
      assert_equal "refresh-1", URI.decode_www_form(http.sent_request.body).to_h.fetch("refresh_token")
    end
  end

  test "raises Unauthorized on a 401 response" do
    with_http(status: 401, body: { "error" => "invalid_grant" }) do
      assert_raises(Railway::Client::Unauthorized) do
        Railway::Client.new(config: stub_config).exchange_code("bad-code")
      end
    end
  end
end
