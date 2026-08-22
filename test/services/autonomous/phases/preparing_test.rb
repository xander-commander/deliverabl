require "test_helper"

class Autonomous::Phases::PreparingTest < ActiveSupport::TestCase
  FakeGithubClient = Struct.new(:token) do
    def scoped_installation_token(_installation)
      token || "ghs_faketoken"
    end
  end

  class FakeEnvironment
    attr_reader :codespace_name, :seed_commands, :pushed

    def initialize(status:)
      @status = status
      @seed_commands = []
      @pushed = nil
    end

    def create!(repo_full_name:, branch:)
      @codespace_name = "fancy-space-1"
    end

    def connect!(external_id)
      @codespace_name = external_id
    end

    def status = @status

    def run_command(command)
      @seed_commands << command
      Coding::ShellExecutor::Result.new(stdout: "", stderr: "", exit_status: 0)
    end

    def commit_and_push!(message:, installation_token:, branch:)
      @pushed = { message: message, installation_token: installation_token, branch: branch }
    end
  end

  def project_with_repo
    project = Project.create!(creator: users(:one), name: "Prep test #{SecureRandom.hex(4)}", client_name: "Demo", project_kind: :personal_project)
    installation = users(:one).github_installations.create!(
      installation_id: SecureRandom.random_number(1_000_000), account_id: 77, account_login: "alex-gh", account_type: "User", repository_selection: "all", permissions: {}
    )
    project.create_github_repository!(github_installation: installation, repository_id: SecureRandom.random_number(1_000_000), owner: "alex-gh", name: project.suggested_repository_name, html_url: "https://github.com/alex-gh/x", private: true, source: :created)
    project
  end

  def preparing_for(build, environment_status:)
    fake_environment = FakeEnvironment.new(status: environment_status)
    stub_class = Class.new
    stub_class.define_singleton_method(:new) { |**_kwargs| fake_environment }
    handler = Autonomous::Phases::Preparing.new(build, environment_class: stub_class, github_client: FakeGithubClient.new)
    [ handler, fake_environment ]
  end

  test "provisions the project's master key regardless of environment status" do
    project = project_with_repo
    build = project.create_autonomous_build!(state: :preparing)
    handler, = preparing_for(build, environment_status: :provisioning)

    handler.call

    assert project.project_secrets.exists?(kind: ProjectSecret::RAILS_MASTER_KEY)
  end

  test "creates a BuildEnvironment record and waits while the environment provisions" do
    project = project_with_repo
    build = project.create_autonomous_build!(state: :preparing)
    handler, environment = preparing_for(build, environment_status: :provisioning)

    result = handler.call

    assert_equal :wait, result
    record = build.reload.build_environment
    assert record.present?
    assert record.provisioning?
    assert_equal "fancy-space-1", record.external_id
    assert_equal "fancy-space-1", environment.codespace_name
  end

  test "seeds the starter template and pushes once the environment is ready, then advances" do
    project = project_with_repo
    build = project.create_autonomous_build!(state: :preparing)
    handler, environment = preparing_for(build, environment_status: :ready)

    result = handler.call

    assert_equal :advance, result
    assert build.reload.build_environment.ready?
    assert build.metadata["starter_template_seeded"]
    assert environment.seed_commands.any? { |command| command.include?("git commit -m") }
    assert_equal "master", environment.pushed[:branch]
    assert_equal "ghs_faketoken", environment.pushed[:installation_token]
  end

  test "does not reseed the starter template on a later call once already seeded" do
    project = project_with_repo
    build = project.create_autonomous_build!(state: :preparing)
    handler, environment = preparing_for(build, environment_status: :ready)
    handler.call

    handler2, environment2 = preparing_for(build, environment_status: :ready)
    handler2.call

    assert_empty environment2.seed_commands
    assert environment.seed_commands.any?
  end

  test "retries when the environment reports failed or terminated" do
    project = project_with_repo
    build = project.create_autonomous_build!(state: :preparing)
    handler, = preparing_for(build, environment_status: :failed)

    result = handler.call

    assert_equal :retry, result
    assert build.reload.build_environment.failed?
  end

  test "retries when the project has no GitHub repository yet" do
    project = Project.create!(creator: users(:one), name: "No repo #{SecureRandom.hex(4)}", client_name: "Demo", project_kind: :personal_project)
    build = project.create_autonomous_build!(state: :preparing)
    handler = Autonomous::Phases::Preparing.new(build)

    assert_equal :retry, handler.call
  end
end
