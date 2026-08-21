require "test_helper"

class Hosting::Providers::RenderTest < ActiveSupport::TestCase
  FakeClient = Struct.new(:postgres_response, :connection_info, :service_response, :deploy_response, :status_response, :error, :calls) do
    def create_postgres(**args)
      record(:create_postgres, args)
      raise error if error

      postgres_response
    end

    def postgres_connection_info(id)
      record(:postgres_connection_info, id)
      connection_info
    end

    def create_image_service(**args)
      record(:create_image_service, args)
      raise error if error

      service_response
    end

    def create_deploy(service_id, **args)
      record(:create_deploy, args.merge(service_id: service_id))
      raise error if error

      deploy_response
    end

    def service(service_id)
      record(:service, service_id)
      raise error if error

      status_response
    end

    def update_env_vars(service_id, **args)
      record(:update_env_vars, args.merge(service_id: service_id))
    end

    def delete_service(service_id) = record(:delete_service, service_id)
    def delete_postgres(postgres_id) = record(:delete_postgres, postgres_id)

    private

    def record(name, payload)
      self.calls ||= []
      calls << [ name, payload ]
    end
  end

  FakeConfig = Struct.new(:default_plan, :default_db_plan, :default_region, keyword_init: true)

  def config
    FakeConfig.new(default_plan: "free", default_db_plan: "free", default_region: "oregon")
  end

  test "provisioning creates a database first, then the image service with the resolved DATABASE_URL" do
    client = FakeClient.new(
      postgres_response: { "id" => "dpg-1" },
      connection_info: { "externalConnectionString" => "postgres://user:pass@host/db" },
      service_response: { "service" => { "id" => "srv-1", "serviceDetails" => { "url" => "https://app.onrender.com" } } }
    )
    provider = Hosting::Providers::Render.new(client: client, config: config)

    result = provider.provision!(name: "proj-1", image_ref: "ghcr.io/x:abc", env_vars: { "RAILS_MASTER_KEY" => "secret" }, pre_deploy_command: "bin/rails db:prepare")

    assert_equal "srv-1", result[:external_service_id]
    assert_equal "dpg-1", result[:external_database_id]
    names = client.calls.map(&:first)
    assert_equal %i[create_postgres postgres_connection_info create_image_service], names
    _, service_args = client.calls.find { |name, _| name == :create_image_service }
    assert_equal "postgres://user:pass@host/db", service_args[:env_vars]["DATABASE_URL"]
  end

  test "wraps a Render::Client::Error as a Hosting::ProvisioningError" do
    client = FakeClient.new(error: Render::Client::Error.new("boom"))
    provider = Hosting::Providers::Render.new(client: client, config: config)

    assert_raises(Hosting::ProvisioningError) do
      provider.provision!(name: "proj-1", image_ref: "ghcr.io/x:abc", env_vars: {}, pre_deploy_command: nil)
    end
  end

  test "maps Render's raw deploy statuses onto :live/:provisioning/:failed" do
    provider_for = ->(status) do
      client = FakeClient.new(status_response: { "serviceDetails" => { "deployStatus" => status } })
      Hosting::Providers::Render.new(client: client, config: config)
    end

    assert_equal :live, provider_for.call("live").status("srv-1")
    assert_equal :provisioning, provider_for.call("build_in_progress").status("srv-1")
    assert_equal :failed, provider_for.call("build_failed").status("srv-1")
    assert_equal :provisioning, provider_for.call("something_unrecognized").status("srv-1")
  end

  test "deploy! triggers a redeploy with a new image" do
    client = FakeClient.new(deploy_response: { "id" => "dep-1", "status" => "queued" })
    provider = Hosting::Providers::Render.new(client: client, config: config)

    result = provider.deploy!("srv-1", image_ref: "ghcr.io/x:def")

    assert_equal "dep-1", result[:deploy_id]
    assert_equal [ [ :create_deploy, { image_url: "ghcr.io/x:def", service_id: "srv-1" } ] ], client.calls
  end

  test "destroy! removes both the service and the database, tolerating either already being gone" do
    client = FakeClient.new
    provider = Hosting::Providers::Render.new(client: client, config: config)

    provider.destroy!("srv-1", external_database_id: "dpg-1")

    assert_equal [ [ :delete_service, "srv-1" ], [ :delete_postgres, "dpg-1" ] ], client.calls
  end
end
