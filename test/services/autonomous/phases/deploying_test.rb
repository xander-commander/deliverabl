require "test_helper"

class Autonomous::Phases::DeployingTest < ActiveSupport::TestCase
  class FakeEnvironment
    def initialize(status: :ready) = @status = status
    def connect!(external_id) = @connected_to = external_id
    def status = @status
    def read_file(_p) = ""
    def write_file(*) = nil
    def run_command(command)
      stdout = command.start_with?("git rev-parse") ? "abc1234\n" : ""
      Coding::ShellExecutor::Result.new(stdout: stdout, stderr: "", exit_status: 0)
    end
    def search_code(_q) = ""
  end

  FakeHttp = Struct.new(:response) { def request(_r) = response }

  FakeProvider = Struct.new(:status_value, :url_value, :calls) do
    def provision!(**args)
      self.calls ||= []
      calls << [ :provision!, args ]
      { external_service_id: "srv-1", external_database_id: "dpg-1", url: url_value, metadata: {} }
    end

    def status(_id, metadata: {})
      self.calls ||= []
      calls << [ :status ]
      status_value
    end

    def url(_id, metadata: {}) = url_value
  end

  def build_with_repo_and_environment
    project = Project.create!(creator: users(:one), name: "Deploy test #{SecureRandom.hex(4)}", client_name: "Demo", project_kind: :personal_project)
    installation = users(:one).github_installations.create!(
      installation_id: SecureRandom.random_number(1_000_000), account_id: 1, account_login: "alex-gh", account_type: "User", repository_selection: "all", permissions: {}
    )
    project.create_github_repository!(github_installation: installation, repository_id: SecureRandom.random_number(1_000_000), owner: "alex-gh", name: project.suggested_repository_name, html_url: "https://github.com/alex-gh/x", private: true, source: :created)
    build = project.create_autonomous_build!(state: :deploying)
    build.create_build_environment!(provider: :codespace, status: :ready, repo_full_name: "alex-gh/x", branch: "main", external_id: "space-1")
    build
  end

  def handler_for(build, environment, provider)
    stub_class = Class.new
    stub_class.define_singleton_method(:new) { |**_kwargs| environment }
    Autonomous::Phases::Deploying.new(build, environment_class: stub_class, github_client: Object.new, provider: provider)
  end

  test "retries when there is no repository or build environment yet" do
    project = Project.create!(creator: users(:one), name: "No env #{SecureRandom.hex(4)}", client_name: "Demo", project_kind: :personal_project)
    build = project.create_autonomous_build!(state: :deploying)

    assert_equal :retry, Autonomous::Phases::Deploying.new(build).call
  end

  test "publishes an image and starts provisioning, then waits" do
    build = build_with_repo_and_environment
    provider = FakeProvider.new
    registry_config = Rails.application.config.x.container_registry
    original = [ registry_config.host, registry_config.namespace, registry_config.username, registry_config.token ]
    registry_config.host = "ghcr.io"
    registry_config.namespace = "deliverabl"
    registry_config.username = "deliverabl-bot"
    registry_config.token = "ghp_secret"

    result = handler_for(build, FakeEnvironment.new, provider).call

    assert_equal :wait, result
    assert build.reload.deployment.present?
    assert_equal "srv-1", build.deployment.external_service_id
    _, args = provider.calls.sole
    assert_includes args[:image_ref], "abc1234"
  ensure
    registry_config.host, registry_config.namespace, registry_config.username, registry_config.token = original
  end

  test "build_image skips building a Docker image for a Railway provider, since it deploys straight from GitHub" do
    build = build_with_repo_and_environment
    connection = build.project.creator.railway_connections.create!(external_account_id: "acct_1", access_token: "tok")
    provider = Hosting::Providers::Railway.new(connection: connection, client: Object.new)
    handler = Autonomous::Phases::Deploying.new(build, provider: provider)

    assert_nil handler.send(:build_image, FakeEnvironment.new, provider)
  end

  test "keeps waiting while the provider still reports provisioning" do
    build = build_with_repo_and_environment
    build.create_deployment!(provider: :render, external_service_id: "srv-1", external_database_id: "dpg-1", status: :provisioning)
    provider = FakeProvider.new(status_value: :provisioning)

    result = handler_for(build, FakeEnvironment.new, provider).call

    assert_equal :wait, result
  end

  test "retries when the provider reports the deploy failed" do
    build = build_with_repo_and_environment
    build.create_deployment!(provider: :render, external_service_id: "srv-1", external_database_id: "dpg-1", status: :provisioning)
    provider = FakeProvider.new(status_value: :failed)

    result = handler_for(build, FakeEnvironment.new, provider).call

    assert_equal :retry, result
    assert build.deployment.reload.failed?
  end

  test "advances once live and the deployed URL passes a health check" do
    build = build_with_repo_and_environment
    build.create_deployment!(provider: :render, external_service_id: "srv-1", external_database_id: "dpg-1", status: :provisioning)
    provider = FakeProvider.new(status_value: :live, url_value: "https://app.onrender.com")

    ok_response = Net::HTTPOK.new("1.1", "200", "OK")
    original_start = Net::HTTP.method(:start)
    Net::HTTP.define_singleton_method(:start) { |*, **, &block| block.call(FakeHttp.new(ok_response)) }

    result = handler_for(build, FakeEnvironment.new, provider).call

    assert_equal :advance, result
    build.reload
    assert_equal "https://app.onrender.com", build.deploy_url
    assert build.deployed_at.present?
    assert build.deployment_health_checked_at.present?
    assert build.deployment.reload.live?
  ensure
    Net::HTTP.define_singleton_method(:start, original_start)
  end

  test "retries, without an explicit provider, when the project creator has no connected Railway account" do
    build = build_with_repo_and_environment
    registry_config = Rails.application.config.x.container_registry
    original = [ registry_config.host, registry_config.namespace, registry_config.username, registry_config.token ]
    registry_config.host, registry_config.namespace, registry_config.username, registry_config.token = "ghcr.io", "deliverabl", "bot", "ghp_secret"
    stub_class = Class.new
    stub_class.define_singleton_method(:new) { |**_kwargs| FakeEnvironment.new }
    handler = Autonomous::Phases::Deploying.new(build, environment_class: stub_class, github_client: Object.new)

    result = handler.call

    assert_equal :retry, result
    assert_nil build.reload.deployment
  ensure
    registry_config.host, registry_config.namespace, registry_config.username, registry_config.token = original
  end

  test "retries when live but the health check fails" do
    build = build_with_repo_and_environment
    build.create_deployment!(provider: :render, external_service_id: "srv-1", external_database_id: "dpg-1", status: :provisioning)
    provider = FakeProvider.new(status_value: :live, url_value: "https://app.onrender.com")

    error_response = Net::HTTPInternalServerError.new("1.1", "500", "Error")
    original_start = Net::HTTP.method(:start)
    Net::HTTP.define_singleton_method(:start) { |*, **, &block| block.call(FakeHttp.new(error_response)) }

    result = handler_for(build, FakeEnvironment.new, provider).call

    assert_equal :retry, result
    assert_nil build.reload.deploy_url
  ensure
    Net::HTTP.define_singleton_method(:start, original_start)
  end
end
