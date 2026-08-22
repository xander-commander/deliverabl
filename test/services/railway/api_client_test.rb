require "test_helper"

class Railway::ApiClientTest < ActiveSupport::TestCase
  FakeHttp = Struct.new(:responses, :requests) do
    def request(req)
      self.requests ||= []
      requests << req
      responses.shift
    end
  end

  FakeOauthClient = Struct.new(:refreshed_with, :refresh_response) do
    def refresh_access_token(refresh_token)
      self.refreshed_with = refresh_token
      refresh_response || { "access_token" => "new-access-token", "expires_in" => 3600 }
    end
  end

  def json_response(code, body)
    response = { 200 => Net::HTTPOK, 401 => Net::HTTPUnauthorized }.fetch(code).new("1.1", code.to_s, "")
    response.instance_variable_set(:@read, true)
    response.instance_variable_set(:@body, JSON.generate(body))
    response
  end

  def with_http(*responses)
    http = FakeHttp.new(responses)
    original_start = Net::HTTP.method(:start)
    Net::HTTP.define_singleton_method(:start) { |*, **, &block| block.call(http) }
    yield http
  ensure
    Net::HTTP.define_singleton_method(:start, original_start)
  end

  def build_connection(access_token_expires_at: 1.hour.from_now)
    users(:one).railway_connections.create!(
      external_account_id: "acct_1", access_token: "tok", refresh_token: "refresh-1",
      access_token_expires_at: access_token_expires_at
    )
  end

  test "project_create posts the mutation and returns the created project" do
    connection = build_connection
    with_http(json_response(200, { "data" => { "projectCreate" => { "id" => "proj-1", "name" => "demo" } } })) do |http|
      result = Railway::ApiClient.new(connection: connection).project_create(name: "demo")

      assert_equal "proj-1", result["id"]
      assert_equal "Bearer tok", http.requests.first["Authorization"]
    end
  end

  test "default_environment_id prefers the production environment" do
    connection = build_connection
    body = { "data" => { "project" => { "environments" => { "edges" => [
      { "node" => { "id" => "env-staging", "name" => "staging" } },
      { "node" => { "id" => "env-prod", "name" => "production" } }
    ] } } } }
    with_http(json_response(200, body)) do
      assert_equal "env-prod", Railway::ApiClient.new(connection: connection).default_environment_id("proj-1")
    end
  end

  test "automatically refreshes an expired access token before making a call" do
    connection = build_connection(access_token_expires_at: 1.hour.ago)
    oauth_client = FakeOauthClient.new
    with_http(json_response(200, { "data" => { "projectCreate" => { "id" => "proj-1" } } })) do |http|
      Railway::ApiClient.new(connection: connection, oauth_client: oauth_client).project_create(name: "demo")

      assert_equal "refresh-1", oauth_client.refreshed_with
      assert_equal "new-access-token", connection.reload.access_token
      assert_equal "Bearer new-access-token", http.requests.first["Authorization"]
    end
  end

  test "refreshes once on a 401 mid-request and retries the same call" do
    connection = build_connection
    oauth_client = FakeOauthClient.new
    with_http(
      json_response(401, { "errors" => [ { "message" => "Unauthenticated" } ] }),
      json_response(200, { "data" => { "projectCreate" => { "id" => "proj-1" } } })
    ) do |http|
      result = Railway::ApiClient.new(connection: connection, oauth_client: oauth_client).project_create(name: "demo")

      assert_equal "proj-1", result["id"]
      assert_equal "refresh-1", oauth_client.refreshed_with
      assert_equal 2, http.requests.size
    end
  end

  test "raises Unauthorized when there is no refresh token to fall back on" do
    connection = build_connection
    connection.update_columns(refresh_token: nil)
    with_http(json_response(401, { "errors" => [ { "message" => "Unauthenticated" } ] })) do
      assert_raises(Railway::ApiClient::Unauthorized) do
        Railway::ApiClient.new(connection: connection).project_create(name: "demo")
      end
    end
  end

  test "raises the GraphQL error message when the API returns an errors array" do
    connection = build_connection
    with_http(json_response(200, { "errors" => [ { "message" => "Project name already taken" } ] })) do
      error = assert_raises(Railway::ApiClient::Error) { Railway::ApiClient.new(connection: connection).project_create(name: "demo") }
      assert_equal "Project name already taken", error.message
    end
  end

  test "service_create_from_repo links the service to a GitHub repo instead of an image" do
    connection = build_connection
    with_http(json_response(200, { "data" => { "serviceCreate" => { "id" => "svc-1", "name" => "cool-app" } } })) do |http|
      result = Railway::ApiClient.new(connection: connection).service_create_from_repo(project_id: "proj-1", name: "cool-app", repo: "acme/cool-app", branch: "master")

      assert_equal "svc-1", result["id"]
      body = JSON.parse(http.requests.first.body)
      assert_equal({ "repo" => "acme/cool-app" }, body["variables"]["input"]["source"])
      assert_equal "master", body["variables"]["input"]["branch"]
    end
  end

  test "redeploy_latest triggers a deploy without changing the service's source" do
    connection = build_connection
    with_http(json_response(200, { "data" => { "serviceInstanceDeploy" => "deploy-3" } })) do |http|
      result = Railway::ApiClient.new(connection: connection).redeploy_latest(environment_id: "env-1", service_id: "svc-1")

      assert_equal "deploy-3", result
      assert_equal 1, http.requests.size
    end
  end

  test "deploy_image updates the service instance source then triggers a deploy" do
    connection = build_connection
    with_http(
      json_response(200, { "data" => { "serviceInstanceUpdate" => true } }),
      json_response(200, { "data" => { "serviceInstanceDeploy" => "deploy-1" } })
    ) do |http|
      result = Railway::ApiClient.new(connection: connection).deploy_image(environment_id: "env-1", service_id: "svc-1", image: "ghcr.io/x:abc")

      assert_equal "deploy-1", result
      assert_equal 2, http.requests.size
    end
  end
end
