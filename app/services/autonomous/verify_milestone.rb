module Autonomous
  # Two-layer verification: automated (the project's real test suite, run inside the
  # isolated environment) and LLM-graded (Ai::VerifyMilestoneItem, OpenAI). An item
  # only counts as satisfied if both layers agree — this is what "verify instead of
  # trusting completion claims" means concretely. Never marks anything complete
  # itself; that only happens once Autonomous::Phases::SavingStep commits the result.
  class VerifyMilestone
    TEST_COMMAND = "bin/rails test"

    def initialize(build:, milestone:, workspace:, coding_agent_run:, ai_client: Rails.application.config.x.ai.client_factory.call)
      @build = build
      @milestone = milestone
      @workspace = workspace
      @coding_agent_run = coding_agent_run
      @ai_client = ai_client
    end

    def call
      automated = run_automated_checks
      llm = run_llm_grading
      passed = automated[:passed] && llm[:all_satisfied]

      report = QaReport.create!(
        autonomous_build: @build,
        milestone: @milestone,
        kind: :milestone_verification,
        status: passed ? :passed : :failed,
        attempt_number: @build.current_phase_attempt + 1,
        checks_payload: { "automated" => automated.stringify_keys, "llm_graded" => llm[:results] },
        findings: passed ? [] : failing_findings(automated, llm)
      )

      { passed: passed, report: report, failing_items: llm[:results].reject { |result| result["satisfied"] }, automated: automated }
    end

    private

    def run_automated_checks
      result = @workspace.run_command(TEST_COMMAND)
      { passed: result.exit_status.zero?, exit_status: result.exit_status, stdout: result.stdout.last(4_000), stderr: result.stderr.last(4_000) }
    rescue Coding::CommandFailedError => error
      { passed: false, exit_status: nil, stdout: "", stderr: error.message }
    end

    def run_llm_grading
      items = @milestone.milestone_items.where(completed: false).to_a
      return { all_satisfied: true, results: [] } if items.empty?

      file_contents = Array(@coding_agent_run&.files_changed).index_with { |path| safe_read(path) }
      data = Ai::VerifyMilestoneItem.new(
        project: @build.project, user: @build.project.creator, milestone: @milestone,
        items: items, file_contents: file_contents, client: @ai_client
      ).call
      results = data["results"]
      { all_satisfied: results.any? && results.all? { |result| result["satisfied"] }, results: results }
    end

    def safe_read(path)
      @workspace.read_file(path)
    rescue Coding::CommandFailedError
      nil
    end

    def failing_findings(automated, llm)
      findings = []
      findings << { "type" => "automated_test_failure", "detail" => automated[:stderr].presence || "Tests failed (exit #{automated[:exit_status]})" } unless automated[:passed]
      llm[:results].reject { |result| result["satisfied"] }.each do |result|
        findings << { "type" => "unsatisfied_item", "item_id" => result["item_id"], "detail" => result["reasoning"] }
      end
      findings
    end
  end
end
