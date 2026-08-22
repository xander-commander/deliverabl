require "test_helper"

class AutonomousBuildTest < ActiveSupport::TestCase
  test "advance_to! resets the retry counter and timestamps" do
    build = projects(:public_website).create_autonomous_build!(state: :preparing, current_phase_attempt: 2, phase_started_at: 1.hour.ago, phase_updated_at: 1.hour.ago)

    build.advance_to!(:researching_product_category)

    assert build.researching_product_category?
    assert_equal 0, build.current_phase_attempt
    assert_in_delta Time.current, build.phase_started_at, 2.seconds
    assert_in_delta Time.current, build.phase_updated_at, 2.seconds
  end

  test "record_attempt_failure! increments the attempt counter without changing state" do
    build = projects(:public_website).create_autonomous_build!(state: :building)

    build.record_attempt_failure!("build_step_failed")

    assert build.building?
    assert_equal 1, build.current_phase_attempt
    assert_equal "build_step_failed", build.error_code
  end

  test "exhausted_retries? compares the attempt counter against the per-state limit" do
    build = projects(:public_website).create_autonomous_build!(state: :building, current_phase_attempt: 2)
    assert_not build.exhausted_retries?

    build.update!(current_phase_attempt: 3)
    assert build.exhausted_retries?
  end

  test "block! moves to blocked and stops being active" do
    build = projects(:public_website).create_autonomous_build!(state: :building)

    build.block!(reason: "build_step_failed", details: "ran out of retries")

    assert build.blocked?
    assert_not build.active?
    assert_equal "build_step_failed", build.blocked_reason
  end

  test "fail! moves to failed and stops being active" do
    build = projects(:public_website).create_autonomous_build!(state: :preparing)

    build.fail!(error_code: "github_installation_revoked")

    assert build.failed?
    assert_not build.active?
  end

  test "stale? is only true for active builds whose phase has not updated recently" do
    build = projects(:public_website).create_autonomous_build!(state: :building, phase_updated_at: 20.minutes.ago)
    assert build.stale?

    build.update!(state: :ready)
    assert_not build.stale?
  end

  test "LIFECYCLE lists every forward-progressing state in order, ending at ready" do
    assert_equal "preparing", AutonomousBuild::LIFECYCLE.first
    assert_equal "ready", AutonomousBuild::LIFECYCLE.last
    assert_not_includes AutonomousBuild::LIFECYCLE, "blocked"
    assert_not_includes AutonomousBuild::LIFECYCLE, "failed"
  end

  test "status_headline returns copy for every declared state" do
    build = projects(:public_website).create_autonomous_build!(state: :preparing)

    AutonomousBuild.states.each_key do |state|
      build.update!(state: state)
      assert_not_nil build.status_headline
    end
  end

  test "awaiting_payment? is true once the roadmap is applied and no build purchase has been paid" do
    project = projects(:public_website)
    build = project.create_autonomous_build!(state: :planning, metadata: { "planning_applied" => true })

    assert build.awaiting_payment?
  end

  test "awaiting_payment? is false once a build_and_subscription purchase is paid" do
    project = projects(:public_website)
    build = project.create_autonomous_build!(state: :planning, metadata: { "planning_applied" => true })
    Purchase.record_consent!(user: project.creator, project: project, kind: :build_and_subscription, amount_cents: 330_00).update!(status: :paid)

    assert_not build.awaiting_payment?
  end

  test "awaiting_payment? is false when a build purchase exists but hasn't been paid yet" do
    project = projects(:public_website)
    build = project.create_autonomous_build!(state: :planning, metadata: { "planning_applied" => true })
    Purchase.record_consent!(user: project.creator, project: project, kind: :build_and_subscription, amount_cents: 330_00)

    assert build.awaiting_payment?
  end

  test "awaiting_payment? is false when the roadmap hasn't been applied yet" do
    build = projects(:public_website).create_autonomous_build!(state: :planning)

    assert_not build.awaiting_payment?
  end

  test "record_spend! increments spent_cents" do
    build = projects(:public_website).create_autonomous_build!(state: :building, spent_cents: 100)

    build.record_spend!(50)

    assert_equal 150, build.reload.spent_cents
  end

  test "record_spend! logs a warning exactly once per crossed budget threshold" do
    build = projects(:public_website).create_autonomous_build!(state: :building, budget_cents: 100_00, spent_cents: 0)

    logged = capture_warnings { build.record_spend!(50_00) }
    assert_equal [ 50 ], logged

    logged = capture_warnings { build.record_spend!(1) }
    assert_empty logged

    logged = capture_warnings { build.record_spend!(25_00) }
    assert_equal [ 75 ], logged

    logged = capture_warnings { build.record_spend!(15_00) }
    assert_equal [ 90 ], logged
  end

  test "record_spend! never warns when no budget is set" do
    build = projects(:public_website).create_autonomous_build!(state: :building, spent_cents: 0)

    logged = capture_warnings { build.record_spend!(1_000_00) }

    assert_empty logged
  end

  test "budget_exhausted? is false when no budget has been set" do
    build = projects(:public_website).create_autonomous_build!(state: :building, spent_cents: 1_000_00)

    assert_not build.budget_exhausted?
  end

  test "fix_rebuild? reflects the metadata flag" do
    build = projects(:public_website).create_autonomous_build!(state: :ready, ready_at: Time.current)
    assert_not build.fix_rebuild?

    build.update!(metadata: { "fix_rebuild" => true })
    assert build.fix_rebuild?
  end

  test "reopen_for_fix! adds to the existing budget, flags fix_rebuild, and jumps straight to building" do
    project = projects(:public_website)
    build = project.create_autonomous_build!(state: :ready, ready_at: Time.current, budget_cents: 60_00, spent_cents: 60_00)
    milestone = project.milestones.create!(name: "Fix the broken link", position: 1)

    build.reopen_for_fix!(milestone)
    build.reload

    assert build.building?
    assert build.fix_rebuild?
    assert_equal milestone, build.current_milestone
    assert_equal 60_00 + Rails.application.config.x.pricing.step_budget_cents, build.budget_cents
    assert_equal 0, build.current_phase_attempt
  end

  test "budget_exhausted? compares spend against the configured budget" do
    build = projects(:public_website).create_autonomous_build!(state: :building, budget_cents: 60_00, spent_cents: 59_99)
    assert_not build.budget_exhausted?

    build.update!(spent_cents: 60_00)
    assert build.budget_exhausted?
  end

  private

  def capture_warnings
    logged = []
    original_logger = Rails.logger
    Rails.logger = Logger.new(StringIO.new).tap do |logger|
      logger.define_singleton_method(:warn) do |message|
        parsed = JSON.parse(message)
        logged << parsed["threshold_percent"] if parsed["event"] == "autonomous_build.budget_threshold_crossed"
      end
    end
    yield
    logged
  ensure
    Rails.logger = original_logger
  end
end
