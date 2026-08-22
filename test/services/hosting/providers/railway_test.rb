require "test_helper"

class Hosting::Providers::RailwayTest < ActiveSupport::TestCase
  FakeApiClient = Struct.new(
    :project, :environment_id, :db_service, :app_service, :domain, :deploy_id, :status_value, :error, :calls
  ) do
    def project_create(**args)
      record(:project_create, args)
      raise error if error

      project || { "id" => "proj-1" }
    end

    def default_environment_id(project_id)
      record(:default_environment_id, project_id)
      environment_id || "env-1"
    end

    def service_create(**args)
      record(:service_create, args)
      db_service || { "id" => "db-1" }
    end

    def service_create_from_repo(**args)
      record(:service_create_from_repo, args)
      raise error if error

      app_service || { "id" => "app-1" }
    end

    def volume_create(**args) = record(:volume_create, args)

    def set_variables(**args) = record(:set_variables, args)

    def create_public_domain(**args)
      record(:create_public_domain, args)
      domain
    end

    def redeploy_latest(**args)
      record(:redeploy_latest, args)
      raise error if error

      deploy_id || "deploy-1"
    end

    def latest_deployment_status(**args)
      record(:latest_deployment_status, args)
      raise error if error

      status_value
    end

    def project_delete(project_id) = record(:project_delete, project_id)
    def service_delete(service_id) = record(:service_delete, service_id)

    private

    def record(name, payload)
      self.calls ||= []
      calls << [ name, payload ]
    end
  end

  def connection
    @connection ||= users(:one).railway_connections.create!(external_account_id: "acct_#{SecureRandom.hex(4)}", access_token: "tok")
  end

  test "provision! creates a project, a database service with a volume, the app service, and a public domain" do
    client = FakeApiClient.new(domain: "cool-app-production.up.railway.app")
    provider = Hosting::Providers::Railway.new(connection: connection, client: client)

    result = provider.provision!(name: "cool-app", repo_full_name: "acme/cool-app", branch: "master", env_vars: { "RAILS_MASTER_KEY" => "secret" }, pre_deploy_command: "bin/rails db:prepare")

    assert_equal "app-1", result[:external_service_id]
    assert_equal "https://cool-app-production.up.railway.app", result[:url]
    assert_equal({ "railway_project_id" => "proj-1", "railway_environment_id" => "env-1" }, result[:metadata])
    names = client.calls.map(&:first)
    assert_equal %i[project_create default_environment_id service_create volume_create set_variables service_create_from_repo set_variables create_public_domain redeploy_latest], names
  end

  test "provision! wires DATABASE_URL to the database service's internal hostname" do
    client = FakeApiClient.new
    provider = Hosting::Providers::Railway.new(connection: connection, client: client)

    provider.provision!(name: "cool-app", repo_full_name: "acme/cool-app", branch: "master", env_vars: {}, pre_deploy_command: nil)

    _, app_vars_call = client.calls.reverse.find { |name, args| name == :set_variables && args[:service_id] == "app-1" }
    assert_match %r{\Apostgresql://app:.+@db\.railway\.internal:5432/app\z}, app_vars_call[:variables]["DATABASE_URL"]
  end

  test "provision! wraps a Railway::ApiClient::Error as a Hosting::ProvisioningError" do
    client = FakeApiClient.new(error: Railway::ApiClient::Error.new("boom"))
    provider = Hosting::Providers::Railway.new(connection: connection, client: client)

    assert_raises(Hosting::ProvisioningError) do
      provider.provision!(name: "cool-app", repo_full_name: "acme/cool-app", branch: "master", env_vars: {}, pre_deploy_command: nil)
    end
  end

  test "deploy! nudges a redeploy of the latest commit using the stored environment id" do
    client = FakeApiClient.new(deploy_id: "deploy-2")
    provider = Hosting::Providers::Railway.new(connection: connection, client: client)

    result = provider.deploy!("app-1", metadata: { "railway_environment_id" => "env-1" })

    assert_equal "deploy-2", result[:deploy_id]
    assert_equal [ [ :redeploy_latest, { environment_id: "env-1", service_id: "app-1" } ] ], client.calls
  end

  test "status maps Railway's raw deployment status onto :live/:provisioning/:failed" do
    metadata = { "railway_project_id" => "proj-1", "railway_environment_id" => "env-1" }

    assert_equal :live, Hosting::Providers::Railway.new(connection: connection, client: FakeApiClient.new(status_value: "SUCCESS")).status("app-1", metadata: metadata)
    assert_equal :provisioning, Hosting::Providers::Railway.new(connection: connection, client: FakeApiClient.new(status_value: "BUILDING")).status("app-1", metadata: metadata)
    assert_equal :failed, Hosting::Providers::Railway.new(connection: connection, client: FakeApiClient.new(status_value: "CRASHED")).status("app-1", metadata: metadata)
  end

  test "status raises ProvisioningError when the stored metadata is missing the project/environment ids" do
    provider = Hosting::Providers::Railway.new(connection: connection, client: FakeApiClient.new)

    assert_raises(Hosting::ProvisioningError) { provider.status("app-1", metadata: {}) }
  end

  test "destroy! deletes the whole project when its id is known, cleaning up every service under it" do
    client = FakeApiClient.new
    provider = Hosting::Providers::Railway.new(connection: connection, client: client)

    provider.destroy!("app-1", metadata: { "railway_project_id" => "proj-1" })

    assert_equal [ [ :project_delete, "proj-1" ] ], client.calls
  end

  test "destroy! falls back to deleting just the service when no project id is known" do
    client = FakeApiClient.new
    provider = Hosting::Providers::Railway.new(connection: connection, client: client)

    provider.destroy!("app-1", metadata: {})

    assert_equal [ [ :service_delete, "app-1" ] ], client.calls
  end
end
