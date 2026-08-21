require "test_helper"

class Autonomous::RunFinalAuditTest < ActiveSupport::TestCase
  PASS = { passed: true, findings: [] }.freeze

  def build_with_live_deployment(url: "https://app.onrender.com")
    build = projects(:public_website).create_autonomous_build!(state: :final_verification)
    build.create_deployment!(provider: :render, external_service_id: "srv-1", status: :live, url: url)
    build
  end

  test "passes and records a passed QaReport when every check succeeds" do
    build = build_with_live_deployment
    result = with_stubbed_checks(health: true) { Autonomous::RunFinalAudit.new(build: build).call }

    assert result[:passed]
    assert result[:report].passed?
    assert_empty result[:report].findings
  end

  test "fails and records findings when the browser QA check fails" do
    build = build_with_live_deployment
    result = with_stubbed_checks(health: true, browser_qa: { passed: false, findings: [ { "type" => "error_page_detected", "detail" => "boom" } ] }) do
      Autonomous::RunFinalAudit.new(build: build).call
    end

    assert_not result[:passed]
    assert result[:report].failed?
    assert_equal 1, result[:report].findings.size
  end

  test "fails when the deployment is unhealthy even if browser checks pass" do
    build = build_with_live_deployment
    result = with_stubbed_checks(health: false) { Autonomous::RunFinalAudit.new(build: build).call }

    assert_not result[:passed]
    assert_equal "deployment_unhealthy", result[:report].findings.sole["type"]
  end

  test "fails when requirements coverage does not confirm a required capability" do
    build = build_with_live_deployment
    result = with_stubbed_checks(
      health: true,
      requirements_coverage: { passed: false, findings: [ { "type" => "requirement_not_confirmed", "detail" => "password reset: no matching route" } ] }
    ) { Autonomous::RunFinalAudit.new(build: build).call }

    assert_not result[:passed]
  end

  test "fails when the design-quality review does not confirm the app feels designed" do
    build = build_with_live_deployment
    result = with_stubbed_checks(
      health: true,
      category_quality: { passed: false, findings: [ { "type" => "design_quality_below_bar", "detail" => "looks like a default scaffold" } ] }
    ) { Autonomous::RunFinalAudit.new(build: build).call }

    assert_not result[:passed]
  end

  private

  CHECK_CLASSES = {
    browser_qa: Autonomous::RunDeployedBrowserQa,
    sample_account: Autonomous::VerifySampleAccount,
    requirements_coverage: Autonomous::VerifyRequirementsCoverage,
    generated_artifacts: Autonomous::InspectGeneratedArtifacts,
    category_quality: Autonomous::ReviewCategoryQuality
  }.freeze

  def with_stubbed_checks(health:, **overrides)
    originals = { health: Autonomous::VerifyDeploymentHealth.instance_method(:call) }
    Autonomous::VerifyDeploymentHealth.define_method(:call) { health }

    CHECK_CLASSES.each do |key, klass|
      originals[key] = klass.instance_method(:call)
      result = overrides.fetch(key, PASS)
      klass.define_method(:call) { result }
    end

    yield
  ensure
    Autonomous::VerifyDeploymentHealth.define_method(:call, originals.fetch(:health))
    CHECK_CLASSES.each { |key, klass| klass.define_method(:call, originals.fetch(key)) }
  end
end
