module Autonomous
  # Thin orchestrator, not a monolith — assembles the current final-QA gate from
  # independent, decomposed checks and persists one QaReport. Only the checks
  # that are actually built so far are included (deployment health + browser-level
  # homepage QA + a sample-login-form reachability check); requirements-coverage
  # grading, generated-artifact inspection, and design-quality review are real gaps
  # this build cannot yet close (they need deeper, not-yet-built LLM-graded
  # services) — this never claims to check them, and a build cannot reach `ready`
  # without passing every check that IS included here.
  class RunFinalAudit
    def initialize(build:)
      @build = build
    end

    def call
      deployment = @build.deployment
      health = Autonomous::VerifyDeploymentHealth.new(url: deployment.url).call
      browser_qa = Autonomous::RunDeployedBrowserQa.new(url: deployment.url).call
      sample_account = Autonomous::VerifySampleAccount.new(base_url: deployment.url).call

      passed = health && browser_qa[:passed] && sample_account[:passed]

      report = QaReport.create!(
        autonomous_build: @build,
        kind: :final_audit,
        status: passed ? :passed : :failed,
        attempt_number: @build.current_phase_attempt + 1,
        checks_payload: {
          "deployment_health" => health,
          "browser_qa" => browser_qa.except(:findings),
          "sample_account" => sample_account.except(:findings)
        },
        findings: passed ? [] : Array(browser_qa[:findings]) + Array(sample_account[:findings]) + (health ? [] : [ { "type" => "deployment_unhealthy", "detail" => "The deployed URL did not respond healthily." } ])
      )

      { passed: passed, report: report }
    end
  end
end
