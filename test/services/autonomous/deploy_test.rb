require "test_helper"

class Autonomous::DeployTest < ActiveSupport::TestCase
  FakeProvider = Struct.new(:provision_result, :deploy_result, :calls) do
    def provision!(**args)
      self.calls ||= []
      calls << [ :provision!, args ]
      provision_result
    end

    def deploy!(external_service_id, **args)
      self.calls ||= []
      calls << [ :deploy!, args.merge(external_service_id: external_service_id) ]
      deploy_result
    end
  end

  test "provisions a new Deployment the first time, including the project's own RAILS_MASTER_KEY" do
    build = projects(:public_website).create_autonomous_build!(state: :deploying)
    build.create_build_environment!(provider: :codespace, status: :ready, repo_full_name: "acme/cool-app", branch: "master", external_id: "space-1")
    provider = FakeProvider.new(provision_result: {
      external_service_id: "srv-1", external_database_id: "dpg-1", url: "https://app.onrender.com", metadata: { "x" => 1 }
    })

    deployment = Autonomous::Deploy.new(build: build, image_ref: "ghcr.io/x:abc", provider: provider).call

    assert_equal "srv-1", deployment.external_service_id
    assert_equal "dpg-1", deployment.external_database_id
    assert_equal "https://app.onrender.com", deployment.url
    assert deployment.provisioning?
    _, args = provider.calls.sole
    assert_equal "ghcr.io/x:abc", args[:image_ref]
    assert_equal "acme/cool-app", args[:repo_full_name]
    assert_equal "master", args[:branch]
    assert args[:env_vars].key?("RAILS_MASTER_KEY")
    assert args[:env_vars]["RAILS_MASTER_KEY"].present?
  end

  test "redeploys an existing Deployment instead of provisioning again" do
    build = projects(:public_website).create_autonomous_build!(state: :deploying)
    build.create_deployment!(provider: :render, external_service_id: "srv-1", external_database_id: "dpg-1", status: :live)
    provider = FakeProvider.new(deploy_result: { deploy_id: "dep-2", metadata: { "last_deploy_status" => "queued" } })

    deployment = Autonomous::Deploy.new(build: build, image_ref: "ghcr.io/x:def", provider: provider).call

    assert_equal :deploy!, provider.calls.sole.first
    assert_equal "srv-1", provider.calls.sole.last[:external_service_id]
    assert deployment.provisioning?
    assert_equal "dep-2", deployment.metadata["last_deploy_id"]
  end

  test "redeploy passes the deployment's stored metadata through to the provider" do
    build = projects(:public_website).create_autonomous_build!(state: :deploying)
    build.create_deployment!(provider: :railway, external_service_id: "srv-1", status: :live, metadata: { "railway_project_id" => "proj-1", "railway_environment_id" => "env-1" })
    provider = FakeProvider.new(deploy_result: { deploy_id: "dep-2", metadata: {} })

    Autonomous::Deploy.new(build: build, image_ref: "ghcr.io/x:def", provider: provider).call

    _, args = provider.calls.sole
    assert_equal({ "railway_project_id" => "proj-1", "railway_environment_id" => "env-1" }, args[:metadata])
  end

  test "without an explicit provider, raises NoConnectedAccountError when the creator has no active Railway connection" do
    build = projects(:public_website).create_autonomous_build!(state: :deploying)

    assert_raises(Autonomous::Deploy::NoConnectedAccountError) do
      Autonomous::Deploy.new(build: build, image_ref: "ghcr.io/x:abc")
    end
  end

  test "without an explicit provider, resolves a Hosting::Providers::Railway built from the creator's active connection" do
    build = projects(:public_website).create_autonomous_build!(state: :deploying)
    build.project.creator.railway_connections.create!(external_account_id: "acct_1", access_token: "tok")

    provider = Autonomous::Deploy.default_provider_for(build)

    assert_instance_of Hosting::Providers::Railway, provider
  end

  test "ignores a revoked Railway connection when resolving the default provider" do
    build = projects(:public_website).create_autonomous_build!(state: :deploying)
    build.project.creator.railway_connections.create!(external_account_id: "acct_1", access_token: "tok", revoked_at: Time.current)

    assert_raises(Autonomous::Deploy::NoConnectedAccountError) { Autonomous::Deploy.default_provider_for(build) }
  end
end
