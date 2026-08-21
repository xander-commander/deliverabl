require "test_helper"

class Autonomous::BuildMilestoneTest < ActiveSupport::TestCase
  FakeAiClient = Struct.new(:calls) do
    def generate(**arguments)
      self.calls ||= []
      calls << arguments
      Ai::Client::Result.new(data: { "prompt" => "Base implementation prompt for the milestone." }, response_id: "resp_prompt")
    end
  end

  FakeCodingClient = Struct.new(:prompt_seen) do
    def run(system:, prompt:, tools:, tool_executor:)
      self.prompt_seen = prompt
      tool_executor.call("write_file", { "path" => "app/models/session.rb", "content" => "class Session; end" })
      Coding::ClaudeClient::Result.new(transcript: [], final_text: "Implemented the login flow.", stop_reason: "end_turn", usage: {})
    end
  end

  FakeWorkspace = Struct.new(:writes) do
    def write_file(path, content)
      self.writes ||= []
      writes << [ path, content ]
    end

    def read_file(_path) = ""
    def run_command(_command) = Coding::ShellExecutor::Result.new(stdout: "", stderr: "", exit_status: 0)
    def search_code(_query) = ""
  end

  test "prepends Efficient Usage, Design Quality, and the benchmark brief to the unchanged implementation prompt" do
    project = projects(:public_website)
    build = project.create_autonomous_build!(state: :building)
    build.create_benchmark_brief!(summary_text: "Keep it fast and keyboard-first.")
    build.create_build_environment!(provider: :codespace, status: :ready, repo_full_name: "x/y", branch: "main", external_id: "space-1")
    milestone = milestones(:authentication)
    ai_client = FakeAiClient.new
    coding_client = FakeCodingClient.new
    workspace = FakeWorkspace.new

    result = Autonomous::BuildMilestone.new(build: build, milestone: milestone, workspace: workspace, ai_client: ai_client, coding_client: coding_client).call

    prompt = coding_client.prompt_seen
    assert_includes prompt, "Efficient Claude/Coding-Agent Usage"
    assert_includes prompt, "Design Quality Standard"
    assert_includes prompt, "Keep it fast and keyboard-first."
    assert_includes prompt, "Base implementation prompt for the milestone."
    assert_equal "Implemented the login flow.", result[:final_text]
    assert_equal [ [ "app/models/session.rb", "class Session; end" ] ], workspace.writes
  end

  test "still works without a benchmark brief (not yet researched, or research skipped)" do
    project = projects(:public_website)
    build = project.create_autonomous_build!(state: :building)
    build.create_build_environment!(provider: :codespace, status: :ready, repo_full_name: "x/y", branch: "main", external_id: "space-1")
    milestone = milestones(:authentication)
    coding_client = FakeCodingClient.new

    Autonomous::BuildMilestone.new(build: build, milestone: milestone, workspace: FakeWorkspace.new, ai_client: FakeAiClient.new, coding_client: coding_client).call

    assert_not_includes coding_client.prompt_seen, "Product category benchmark"
  end
end
