require "test_helper"

class Coding::ExecuteMilestoneTest < ActiveSupport::TestCase
  FakeClaudeClient = Struct.new(:result, :calls) do
    def run(**arguments)
      self.calls ||= []
      calls << arguments
      arguments[:tool_executor].call("write_file", { "path" => "app/models/thing.rb", "content" => "class Thing; end" })
      result
    end
  end

  FakeWorkspace = Struct.new(:writes) do
    def write_file(path, content)
      self.writes ||= []
      writes << [ path, content ]
    end

    def read_file(_path) = "file contents"
    def run_command(_command) = Coding::ShellExecutor::Result.new(stdout: "", stderr: "", exit_status: 0)
    def search_code(_query) = ""
  end

  def build_environment_record
    project = projects(:public_website)
    project.create_autonomous_build!(state: :building).create_build_environment!(
      provider: :codespace, status: :ready, repo_full_name: "alex-gh/demo-app", branch: "main", external_id: "fancy-space-1"
    )
  end

  test "records a CodingAgentRun and reports usage through the AiGeneration ledger" do
    environment_record = build_environment_record
    project = environment_record.autonomous_build.project
    milestone = milestones(:authentication)
    client_result = Coding::ClaudeClient::Result.new(
      transcript: [ { type: "message" } ], final_text: "Built the login flow.",
      stop_reason: "end_turn", usage: { "input_tokens" => 40, "output_tokens" => 20 }, model: "claude-sonnet-5", request_id: "msg_1"
    )
    client = FakeClaudeClient.new(client_result)
    workspace = FakeWorkspace.new

    result = nil
    assert_difference -> { AiGeneration.coding_milestone_execution.count }, 1 do
      assert_difference -> { CodingAgentRun.count }, 1 do
        result = Coding::ExecuteMilestone.new(
          project: project, user: users(:one), milestone: milestone,
          build_environment: environment_record, workspace: workspace, prompt: "Build the login flow", client: client
        ).call
      end
    end

    assert_equal "Built the login flow.", result[:final_text]
    assert_equal [ "app/models/thing.rb" ], result[:files_changed]
    run = CodingAgentRun.find(result[:coding_agent_run_id])
    assert run.succeeded?
    assert_equal [ "app/models/thing.rb" ], run.files_changed
    generation = run.ai_generation
    assert generation.succeeded?
    assert_equal 40, generation.input_tokens
    assert_equal 20, generation.output_tokens
    assert_equal 60, generation.total_tokens
    assert_equal "anthropic", generation.provider
    assert_equal Ai::Cost.calculate(model: "claude-sonnet-5", input_tokens: 40, output_tokens: 20), generation.cost_cents
    assert_equal [ [ "app/models/thing.rb", "class Thing; end" ] ], workspace.writes
  end

  test "marks the run and generation failed, then re-raises, when the coding agent errors" do
    environment_record = build_environment_record
    project = environment_record.autonomous_build.project
    milestone = milestones(:authentication)
    failing_client = Object.new
    def failing_client.run(**)
      raise Coding::ProviderError, "boom"
    end
    workspace = FakeWorkspace.new

    assert_raises(Coding::ProviderError) do
      Coding::ExecuteMilestone.new(
        project: project, user: users(:one), milestone: milestone,
        build_environment: environment_record, workspace: workspace, prompt: "Build it", client: failing_client
      ).call
    end

    run = CodingAgentRun.order(:created_at).last
    assert run.failed?
    assert run.ai_generation.failed?
  end
end
