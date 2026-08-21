module Autonomous
  # Thin orchestrator, not a monolith — assembles the final-QA gate from
  # independent, decomposed checks and persists one QaReport. A build cannot reach
  # `ready` without every included check passing. requirements-coverage and
  # category-quality checks are structural/single-page best-effort (see their own
  # service docs for exactly what they do and don't verify) — not a substitute for
  # deeper functional testing, which doesn't exist yet.
  class RunFinalAudit
    def initialize(build:)
      @build = build
    end

    def call
      deployment = @build.deployment
      health = Autonomous::VerifyDeploymentHealth.new(url: deployment.url).call
      browser_qa = Autonomous::RunDeployedBrowserQa.new(url: deployment.url).call
      sample_account = Autonomous::VerifySampleAccount.new(base_url: deployment.url).call
      requirements_coverage = Autonomous::VerifyRequirementsCoverage.new(build: @build).call
      generated_artifacts = Autonomous::InspectGeneratedArtifacts.new(build: @build).call
      category_quality = Autonomous::ReviewCategoryQuality.new(build: @build, url: deployment.url).call

      checks = {
        "deployment_health" => { passed: health, findings: health ? [] : [ { "type" => "deployment_unhealthy", "detail" => "The deployed URL did not respond healthily." } ] },
        "browser_qa" => browser_qa,
        "sample_account" => sample_account,
        "requirements_coverage" => requirements_coverage,
        "generated_artifacts" => generated_artifacts,
        "category_quality" => category_quality
      }
      passed = checks.values.all? { |check| check[:passed] }

      report = QaReport.create!(
        autonomous_build: @build,
        kind: :final_audit,
        status: passed ? :passed : :failed,
        attempt_number: @build.current_phase_attempt + 1,
        checks_payload: checks.transform_values { |check| check.except(:findings) },
        findings: passed ? [] : checks.values.flat_map { |check| Array(check[:findings]) }
      )

      { passed: passed, report: report }
    end
  end
end
