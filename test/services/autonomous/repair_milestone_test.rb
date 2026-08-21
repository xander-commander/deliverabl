require "test_helper"

class Autonomous::RepairMilestoneTest < ActiveSupport::TestCase
  FakeCodingClient = Struct.new(:prompt_seen) do
    def run(system:, prompt:, tools:, tool_executor:)
      self.prompt_seen = prompt
      Coding::ClaudeClient::Result.new(transcript: [], final_text: "Repaired.", stop_reason: "end_turn", usage: {})
    end
  end

  FakeWorkspace = Struct.new(:x) do
    def read_file(_path) = ""
    def write_file(*_args) = nil
    def run_command(_command) = Coding::ShellExecutor::Result.new(stdout: "", stderr: "", exit_status: 0)
    def search_code(_query) = ""
  end

  test "re-invokes BuildMilestone with the specific failures appended to the rebuild prompt" do
    project = projects(:public_website)
    build = project.create_autonomous_build!(state: :verifying_step)
    build.create_build_environment!(provider: :codespace, status: :ready, repo_full_name: "x/y", branch: "main", external_id: "space-1")
    milestone = milestones(:authentication)
    fake_ai_client = Struct.new(:x) { def generate(**) = Ai::Client::Result.new(data: { "prompt" => "Base prompt." }, response_id: "r1") }.new
    original_ai_factory = Rails.application.config.x.ai.client_factory
    original_coding_factory = Rails.application.config.x.coding.client_factory
    coding_client = FakeCodingClient.new
    Rails.application.config.x.ai.client_factory = -> { fake_ai_client }
    Rails.application.config.x.coding.client_factory = -> { coding_client }

    Autonomous::RepairMilestone.new(
      build: build, milestone: milestone, workspace: FakeWorkspace.new,
      failing_items: [ { "item_id" => "1", "reasoning" => "Login form is missing a submit button." } ],
      automated: { passed: false, exit_status: 1, stdout: "", stderr: "1 failure: SessionsControllerTest#test_login" }
    ).call

    assert_includes coding_client.prompt_seen, "Base prompt."
    assert_includes coding_client.prompt_seen, "SessionsControllerTest#test_login"
    assert_includes coding_client.prompt_seen, "Login form is missing a submit button."
  ensure
    Rails.application.config.x.ai.client_factory = original_ai_factory
    Rails.application.config.x.coding.client_factory = original_coding_factory
  end

  test "produces a failure context mentioning both automated and item-level failures" do
    build = projects(:public_website).create_autonomous_build!(state: :verifying_step)
    repair = Autonomous::RepairMilestone.new(
      build: build, milestone: milestones(:authentication), workspace: FakeWorkspace.new,
      failing_items: [ { "item_id" => "1", "reasoning" => "Login form is missing a submit button." } ],
      automated: { passed: false, exit_status: 1, stdout: "", stderr: "1 failure: SessionsControllerTest#test_login" }
    )

    context = repair.send(:failure_context)

    assert_includes context, "SessionsControllerTest#test_login"
    assert_includes context, "Login form is missing a submit button."
  end
end
