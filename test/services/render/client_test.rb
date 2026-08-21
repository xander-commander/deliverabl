require "test_helper"

class Render::ClientTest < ActiveSupport::TestCase
  FakeHttp = Struct.new(:response, :sent_request) do
    def request(req)
      self.sent_request = req
      response
    end
  end

  FakeConfig = Struct.new(:api_key, :owner_id, :registry_credential_id, keyword_init: true)

  def stub_config(overrides = {})
    defaults = { api_key: "render-key", owner_id: "tea-owner", registry_credential_id: "cred-1" }
    FakeConfig.new(**defaults.merge(overrides))
  end

  RESPONSE_CLASSES = { 201 => Net::HTTPCreated, 401 => Net::HTTPUnauthorized, 404 => Net::HTTPNotFound }.freeze

  def with_http(status:, body:)
    response = RESPONSE_CLASSES.fetch(status).new("1.1", status.to_s, "")
    response.instance_variable_set(:@read, true)
    response.instance_variable_set(:@body, JSON.generate(body))
    http = FakeHttp.new(response)
    original_start = Net::HTTP.method(:start)
    Net::HTTP.define_singleton_method(:start) { |*, **, &block| block.call(http) }
    yield http
  ensure
    Net::HTTP.define_singleton_method(:start, original_start)
  end

  test "raises ConfigurationError when the API key or owner id is missing" do
    client = Render::Client.new(config: stub_config(api_key: nil))

    assert_raises(Render::Client::ConfigurationError) { client.create_postgres(name: "x", plan: "free", region: "oregon") }
  end

  test "create_postgres posts the owner id and plan/region" do
    with_http(status: 201, body: { "id" => "dpg-1", "status" => "creating" }) do |http|
      result = Render::Client.new(config: stub_config).create_postgres(name: "proj-db", plan: "free", region: "oregon")

      assert_equal "dpg-1", result["id"]
      body = JSON.parse(http.sent_request.body)
      assert_equal "tea-owner", body["ownerId"]
      assert_equal "free", body["plan"]
    end
  end

  test "create_image_service nests plan/region/preDeployCommand under serviceDetails and includes the registry credential" do
    with_http(status: 201, body: { "service" => { "id" => "srv-1" } }) do |http|
      Render::Client.new(config: stub_config).create_image_service(
        name: "proj-1", image_path: "ghcr.io/deliverabl/proj-1:abc123",
        env_vars: { "RAILS_MASTER_KEY" => "secret" }, plan: "free", region: "oregon",
        pre_deploy_command: "bin/rails db:prepare"
      )

      body = JSON.parse(http.sent_request.body)
      assert_equal "image", body.dig("serviceDetails", "runtime")
      assert_equal "free", body.dig("serviceDetails", "plan")
      assert_equal "bin/rails db:prepare", body.dig("serviceDetails", "preDeployCommand")
      assert_equal "cred-1", body.dig("image", "registryCredentialId")
      assert_equal [ { "key" => "RAILS_MASTER_KEY", "value" => "secret" } ], body["envVars"]
    end
  end

  test "raises Unauthorized on a 401/403 response" do
    with_http(status: 401, body: { "message" => "bad key" }) do
      assert_raises(Render::Client::Unauthorized) do
        Render::Client.new(config: stub_config).service("srv-1")
      end
    end
  end

  test "raises NotFound on a 404 response" do
    with_http(status: 404, body: {}) do
      assert_raises(Render::Client::NotFound) do
        Render::Client.new(config: stub_config).service("missing")
      end
    end
  end
end
