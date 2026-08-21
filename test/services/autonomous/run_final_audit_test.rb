require "test_helper"

class Autonomous::RunFinalAuditTest < ActiveSupport::TestCase
  def build_with_live_deployment(url: "https://app.onrender.com")
    build = projects(:public_website).create_autonomous_build!(state: :final_verification)
    build.create_deployment!(provider: :render, external_service_id: "srv-1", status: :live, url: url)
    build
  end

  test "passes and records a passed QaReport when every check succeeds" do
    build = build_with_live_deployment
    result = with_stubbed_checks(health: true, browser_qa: { passed: true, findings: [] }, sample_account: { passed: true, findings: [] }) do
      Autonomous::RunFinalAudit.new(build: build).call
    end

    assert result[:passed]
    assert result[:report].passed?
    assert_empty result[:report].findings
  end

  test "fails and records findings when the browser QA check fails" do
    build = build_with_live_deployment
    result = with_stubbed_checks(
      health: true,
      browser_qa: { passed: false, findings: [ { "type" => "error_page_detected", "detail" => "boom" } ] },
      sample_account: { passed: true, findings: [] }
    ) { Autonomous::RunFinalAudit.new(build: build).call }

    assert_not result[:passed]
    assert result[:report].failed?
    assert_equal 1, result[:report].findings.size
  end

  test "fails when the deployment is unhealthy even if browser checks pass" do
    build = build_with_live_deployment
    result = with_stubbed_checks(health: false, browser_qa: { passed: true, findings: [] }, sample_account: { passed: true, findings: [] }) do
      Autonomous::RunFinalAudit.new(build: build).call
    end

    assert_not result[:passed]
    assert_equal "deployment_unhealthy", result[:report].findings.sole["type"]
  end

  private

  def with_stubbed_checks(health:, browser_qa:, sample_account:)
    original_health = Autonomous::VerifyDeploymentHealth.instance_method(:call)
    original_browser = Autonomous::RunDeployedBrowserQa.instance_method(:call)
    original_sample = Autonomous::VerifySampleAccount.instance_method(:call)

    Autonomous::VerifyDeploymentHealth.define_method(:call) { health }
    Autonomous::RunDeployedBrowserQa.define_method(:call) { browser_qa }
    Autonomous::VerifySampleAccount.define_method(:call) { sample_account }

    yield
  ensure
    Autonomous::VerifyDeploymentHealth.define_method(:call, original_health)
    Autonomous::RunDeployedBrowserQa.define_method(:call, original_browser)
    Autonomous::VerifySampleAccount.define_method(:call, original_sample)
  end
end
