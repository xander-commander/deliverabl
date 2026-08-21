require "test_helper"

class Autonomous::RunPhaseJobRealPhasesTest < ActiveJob::TestCase
  class ImmediatelyReadyEnvironment
    def initialize(**) = @codespace_name = "fancy-space-1"
    attr_reader :codespace_name
    def create!(**) = @codespace_name
    def connect!(external_id) = @codespace_name = external_id
    def status = :ready
    def run_command(_command) = Coding::ShellExecutor::Result.new(stdout: "", stderr: "", exit_status: 0)
    def commit_and_push!(**) = true
  end

  FakeGithubClient = Struct.new(:x) do
    def scoped_installation_token(_installation) = "ghs_faketoken"
  end

  PreparingWithFakes = Struct.new(:build) do
    def call
      Autonomous::Phases::Preparing.new(
        build,
        environment_class: Autonomous::RunPhaseJobRealPhasesTest::ImmediatelyReadyEnvironment,
        github_client: Autonomous::RunPhaseJobRealPhasesTest::FakeGithubClient.new
      ).call
    end
  end

  test "the real chain runs preparing through research, then pauses waiting on requirements" do
    project = users(:one).projects.create!(name: "Real chain test", client_name: "Demo", project_kind: :personal_project)
    installation = users(:one).github_installations.create!(
      installation_id: 555_444, account_id: 77, account_login: "alex-gh", account_type: "User", repository_selection: "all", permissions: {}
    )
    project.create_github_repository!(github_installation: installation, repository_id: 555_445, owner: "alex-gh", name: project.suggested_repository_name, html_url: "https://github.com/alex-gh/x", private: true, source: :created)

    fake_client = Object.new.tap do |client|
      def client.generate(**)
        Ai::Client::Result.new(
          data: {
            "comparable_products" => [ "Example Co" ],
            "functional_patterns" => [],
            "visual_conventions" => [],
            "summary" => "Keep it simple."
          },
          response_id: "resp_chain"
        )
      end
    end
    original_ai_factory = Rails.application.config.x.ai.client_factory
    Rails.application.config.x.ai.client_factory = -> { fake_client }
    Autonomous::RunPhaseJob::PHASE_HANDLERS["preparing"] = PreparingWithFakes
    build = project.create_autonomous_build!(state: :preparing, phase_updated_at: Time.current)

    perform_enqueued_jobs do
      Autonomous::RunPhaseJob.perform_later(build.id)
    end

    build.reload
    assert build.generating_requirements?
    assert build.awaiting_requirements?
    assert project.project_secrets.exists?(kind: ProjectSecret::RAILS_MASTER_KEY)
    assert build.benchmark_brief.present?
    assert build.build_environment.ready?
    assert build.metadata["starter_template_seeded"]
  ensure
    Rails.application.config.x.ai.client_factory = original_ai_factory
    Autonomous::RunPhaseJob::PHASE_HANDLERS["preparing"] = Autonomous::Phases::Preparing
  end
end
