require "test_helper"

class Autonomous::Phases::BuildingTest < ActiveSupport::TestCase
  FakeGithubClient = Struct.new(:token) do
    def scoped_installation_token(_installation) = token || "ghs_faketoken"
  end

  class FakeEnvironment
    attr_reader :pushed, :connected_to

    def initialize(status: :ready) = @status = status
    def connect!(external_id) = @connected_to = external_id
    def status = @status
    def commit_and_push!(message:, installation_token:, branch:)
      @pushed = { message: message, installation_token: installation_token, branch: branch }
    end
    def read_file(_path) = ""
    def write_file(*_args) = nil
    def run_command(_command) = Coding::ShellExecutor::Result.new(stdout: "", stderr: "", exit_status: 0)
    def search_code(_query) = ""
  end

  def project_with_repo_and_environment(build_environment_status: :ready)
    project = Project.create!(creator: users(:one), name: "Building test #{SecureRandom.hex(4)}", client_name: "Demo", project_kind: :personal_project)
    installation = users(:one).github_installations.create!(
      installation_id: SecureRandom.random_number(1_000_000), account_id: 1, account_login: "alex-gh", account_type: "User", repository_selection: "all", permissions: {}
    )
    project.create_github_repository!(github_installation: installation, repository_id: SecureRandom.random_number(1_000_000), owner: "alex-gh", name: project.suggested_repository_name, html_url: "https://github.com/alex-gh/x", private: true, source: :created)
    build = project.create_autonomous_build!(state: :building)
    build.create_build_environment!(provider: :codespace, status: build_environment_status, repo_full_name: "alex-gh/#{project.suggested_repository_name}", branch: "main", external_id: "space-1")
    build
  end

  def handler_for(build, environment)
    stub_class = Class.new
    stub_class.define_singleton_method(:new) { |**_kwargs| environment }
    Autonomous::Phases::Building.new(build, environment_class: stub_class, github_client: FakeGithubClient.new)
  end

  test "retries when there is no GitHub repository or build environment yet" do
    project = Project.create!(creator: users(:one), name: "No env #{SecureRandom.hex(4)}", client_name: "Demo", project_kind: :personal_project)
    build = project.create_autonomous_build!(state: :building)

    assert_equal :retry, Autonomous::Phases::Building.new(build).call
  end

  test "advances once there are no incomplete milestones left" do
    build = project_with_repo_and_environment
    build.project.milestones.destroy_all

    result = handler_for(build, FakeEnvironment.new).call

    assert_equal :advance, result
  end

  test "retries while the environment is not yet ready" do
    build = project_with_repo_and_environment
    build.project.milestones.create!(name: "First milestone", position: 1, status: :upcoming)

    result = handler_for(build, FakeEnvironment.new(status: :provisioning)).call

    assert_equal :retry, result
  end

  test "builds the first incomplete milestone, pushes to a non-default review branch, and pauses" do
    build = project_with_repo_and_environment
    milestone = build.project.milestones.create!(name: "Authentication", position: 1, status: :upcoming)
    build.project.milestones.create!(name: "Already done", position: 0, status: :completed)
    fake_ai_client = Struct.new(:x) { def generate(**) = Ai::Client::Result.new(data: { "prompt" => "Implement auth." }, response_id: "r1") }.new
    fake_coding_client = Struct.new(:x) do
      def run(system:, prompt:, tools:, tool_executor:)
        Coding::ClaudeClient::Result.new(transcript: [], final_text: "Built it.", stop_reason: "end_turn", usage: {})
      end
    end.new
    original_ai_factory = Rails.application.config.x.ai.client_factory
    original_coding_factory = Rails.application.config.x.coding.client_factory
    Rails.application.config.x.ai.client_factory = -> { fake_ai_client }
    Rails.application.config.x.coding.client_factory = -> { fake_coding_client }
    environment = FakeEnvironment.new

    result = handler_for(build, environment).call

    assert_equal :pause, result
    assert build.reload.awaiting_review?
    assert_equal "deliverabl/build-#{build.id}", build.review_branch
    assert_equal "deliverabl/build-#{build.id}", environment.pushed[:branch]
    assert_equal "ghs_faketoken", environment.pushed[:installation_token]
    assert_equal milestone.id, build.metadata["last_built_milestone_id"]
  ensure
    Rails.application.config.x.ai.client_factory = original_ai_factory
    Rails.application.config.x.coding.client_factory = original_coding_factory
  end

  test "retries on a Coding::Error without leaving the build stuck silently" do
    build = project_with_repo_and_environment
    build.project.milestones.create!(name: "First milestone", position: 1, status: :upcoming)
    failing_environment = Object.new
    def failing_environment.connect!(*) = raise Coding::WorkspaceError, "lost connection"
    def failing_environment.status = raise Coding::WorkspaceError, "lost connection"
    stub_class = Class.new
    stub_class.define_singleton_method(:new) { |**_kwargs| failing_environment }
    handler = Autonomous::Phases::Building.new(build, environment_class: stub_class, github_client: FakeGithubClient.new)

    result = handler.call

    assert_equal :retry, result
  end
end
