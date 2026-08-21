require "test_helper"

class Autonomous::Phases::VerifyingStepTest < ActiveSupport::TestCase
  class FakeEnvironment
    def initialize(status: :ready, command_result: nil)
      @status = status
      @command_result = command_result || Coding::ShellExecutor::Result.new(stdout: "", stderr: "", exit_status: 0)
    end
    def connect!(external_id) = nil
    def status = @status
    def read_file(_path) = ""
    def run_command(_command) = @command_result
    def search_code(_query) = ""
  end

  def build_with_repo_and_milestone(command_result: nil)
    project = Project.create!(creator: users(:one), name: "Verify test #{SecureRandom.hex(4)}", client_name: "Demo", project_kind: :personal_project)
    installation = users(:one).github_installations.create!(
      installation_id: SecureRandom.random_number(1_000_000), account_id: 1, account_login: "alex-gh", account_type: "User", repository_selection: "all", permissions: {}
    )
    project.create_github_repository!(github_installation: installation, repository_id: SecureRandom.random_number(1_000_000), owner: "alex-gh", name: project.suggested_repository_name, html_url: "https://github.com/alex-gh/x", private: true, source: :created)
    milestone = project.milestones.create!(name: "Authentication", position: 1, status: :current)
    milestone.milestone_items.create!(name: "Build login", position: 1, completed: false)
    build = project.create_autonomous_build!(state: :verifying_step, current_milestone: milestone)
    build.create_build_environment!(provider: :codespace, status: :ready, repo_full_name: "alex-gh/x", branch: "main", external_id: "space-1")
    build
  end

  def handler_for(build, environment)
    stub_class = Class.new
    stub_class.define_singleton_method(:new) { |**_kwargs| environment }
    Autonomous::Phases::VerifyingStep.new(build, environment_class: stub_class, github_client: Object.new)
  end

  test "retries when there is no current milestone" do
    project = Project.create!(creator: users(:one), name: "No milestone #{SecureRandom.hex(4)}", client_name: "Demo", project_kind: :personal_project)
    build = project.create_autonomous_build!(state: :verifying_step)

    assert_equal :retry, Autonomous::Phases::VerifyingStep.new(build).call
  end

  test "advances once both verification layers pass" do
    build = build_with_repo_and_milestone(command_result: Coding::ShellExecutor::Result.new(stdout: "1 passed", stderr: "", exit_status: 0))
    fake_ai_client = Struct.new(:x) do
      def generate(**args)
        item_id = args[:input][/id: (\d+)/, 1]
        Ai::Client::Result.new(data: { "results" => [ { "item_id" => item_id, "satisfied" => true, "reasoning" => "looks right" } ] }, response_id: "r1")
      end
    end.new
    original_factory = Rails.application.config.x.ai.client_factory
    Rails.application.config.x.ai.client_factory = -> { fake_ai_client }

    result = handler_for(build, FakeEnvironment.new).call

    assert_equal :advance, result
  ensure
    Rails.application.config.x.ai.client_factory = original_factory
  end

  test "retries and triggers a repair attempt when verification fails" do
    build = build_with_repo_and_milestone(command_result: Coding::ShellExecutor::Result.new(stdout: "", stderr: "1 failure", exit_status: 1))
    fake_ai_client = Struct.new(:x) do
      def generate(schema_name:, **)
        if schema_name == "milestone_verification"
          Ai::Client::Result.new(data: { "results" => [] }, response_id: "r1")
        else
          Ai::Client::Result.new(data: { "prompt" => "Fix the login flow." }, response_id: "r1")
        end
      end
    end.new
    fake_coding_client = Struct.new(:calls) do
      def run(**args)
        self.calls ||= []
        calls << args
        Coding::ClaudeClient::Result.new(transcript: [], final_text: "tried again", stop_reason: "end_turn", usage: {})
      end
    end.new
    original_ai_factory = Rails.application.config.x.ai.client_factory
    original_coding_factory = Rails.application.config.x.coding.client_factory
    Rails.application.config.x.ai.client_factory = -> { fake_ai_client }
    Rails.application.config.x.coding.client_factory = -> { fake_coding_client }

    result = handler_for(build, FakeEnvironment.new).call

    assert_equal :retry, result
    assert fake_coding_client.calls.present?
  ensure
    Rails.application.config.x.ai.client_factory = original_ai_factory
    Rails.application.config.x.coding.client_factory = original_coding_factory
  end
end
