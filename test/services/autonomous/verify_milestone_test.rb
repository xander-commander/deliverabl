require "test_helper"

class Autonomous::VerifyMilestoneTest < ActiveSupport::TestCase
  FakeWorkspace = Struct.new(:command_result, :files) do
    def run_command(_command) = command_result
    def read_file(path) = (files || {})[path] || ""
  end

  FakeAiClient = Struct.new(:payload) do
    def generate(**) = Ai::Client::Result.new(data: payload, response_id: "resp_1")
  end

  def build_with_environment
    project = projects(:public_website)
    build = project.create_autonomous_build!(state: :verifying_step)
    build.create_build_environment!(provider: :codespace, status: :ready, repo_full_name: "x/y", branch: "main", external_id: "space-1")
    build
  end

  def coding_agent_run_for(build, milestone, files_changed:)
    generation = build.project.ai_generations.create!(user: users(:one), feature: :coding_milestone_execution, status: :succeeded, generated_at: Time.current)
    CodingAgentRun.create!(milestone: milestone, build_environment: build.build_environment, ai_generation: generation, files_changed: files_changed)
  end

  test "passes only when both automated tests and the LLM judge agree" do
    build = build_with_environment
    milestone = milestones(:authentication)
    milestone.milestone_items.update_all(completed: false)
    run = coding_agent_run_for(build, milestone, files_changed: [ "app/controllers/sessions_controller.rb" ])
    workspace = FakeWorkspace.new(Coding::ShellExecutor::Result.new(stdout: "10 passed", stderr: "", exit_status: 0))
    ai_client = FakeAiClient.new({ "results" => milestone.milestone_items.map { |item| { "item_id" => item.id.to_s, "satisfied" => true, "reasoning" => "done" } } })

    result = Autonomous::VerifyMilestone.new(build: build, milestone: milestone, workspace: workspace, coding_agent_run: run, ai_client: ai_client).call

    assert result[:passed]
    assert result[:report].passed?
    assert_empty result[:failing_items]
  end

  test "fails when the automated test suite fails even if the LLM judge is satisfied" do
    build = build_with_environment
    milestone = milestones(:authentication)
    milestone.milestone_items.update_all(completed: false)
    run = coding_agent_run_for(build, milestone, files_changed: [])
    workspace = FakeWorkspace.new(Coding::ShellExecutor::Result.new(stdout: "", stderr: "1 failure", exit_status: 1))
    ai_client = FakeAiClient.new({ "results" => milestone.milestone_items.map { |item| { "item_id" => item.id.to_s, "satisfied" => true, "reasoning" => "done" } } })

    result = Autonomous::VerifyMilestone.new(build: build, milestone: milestone, workspace: workspace, coding_agent_run: run, ai_client: ai_client).call

    assert_not result[:passed]
    assert result[:report].failed?
    assert_equal 1, result[:report].findings.count { |finding| finding["type"] == "automated_test_failure" }
  end

  test "fails when the LLM judge does not confirm an item even if tests pass" do
    build = build_with_environment
    milestone = milestones(:authentication)
    milestone.milestone_items.update_all(completed: false)
    run = coding_agent_run_for(build, milestone, files_changed: [])
    workspace = FakeWorkspace.new(Coding::ShellExecutor::Result.new(stdout: "ok", stderr: "", exit_status: 0))
    ai_client = FakeAiClient.new({ "results" => milestone.milestone_items.map { |item| { "item_id" => item.id.to_s, "satisfied" => false, "reasoning" => "no login form found" } } })

    result = Autonomous::VerifyMilestone.new(build: build, milestone: milestone, workspace: workspace, coding_agent_run: run, ai_client: ai_client).call

    assert_not result[:passed]
    assert_equal 1, result[:failing_items].size
    assert_equal "no login form found", result[:failing_items].first["reasoning"]
  end

  test "treats a milestone with no remaining incomplete items as automatically satisfied on the LLM side" do
    build = build_with_environment
    milestone = milestones(:authentication)
    milestone.milestone_items.update_all(completed: true)
    run = coding_agent_run_for(build, milestone, files_changed: [])
    workspace = FakeWorkspace.new(Coding::ShellExecutor::Result.new(stdout: "ok", stderr: "", exit_status: 0))

    result = Autonomous::VerifyMilestone.new(build: build, milestone: milestone, workspace: workspace, coding_agent_run: run, ai_client: FakeAiClient.new({})).call

    assert result[:passed]
  end
end
