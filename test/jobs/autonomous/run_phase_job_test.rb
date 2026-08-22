require "test_helper"

class Autonomous::RunPhaseJobTest < ActiveJob::TestCase
  test "every lifecycle state has its own registered phase handler — NoOpPhase is only the hash default now" do
    (AutonomousBuild::LIFECYCLE - %w[ready]).each do |state|
      assert_not_equal Autonomous::Phases::NoOpPhase, Autonomous::RunPhaseJob::PHASE_HANDLERS[state],
        "expected #{state} to have a real phase handler registered"
    end
  end

  test "is idempotent once the build has already reached a terminal state" do
    build = projects(:public_website).create_autonomous_build!(state: :ready, ready_at: Time.current)

    assert_no_difference -> { build.reload.updated_at } do
      Autonomous::RunPhaseJob.perform_now(build.id)
    end
  end

  test "a retrying phase blocks the build once retries are exhausted" do
    build = projects(:public_website).create_autonomous_build!(state: :building, current_phase_attempt: 3)
    retrying_handler = Class.new { def initialize(_build) = nil; def call = :retry }

    original_handler = Autonomous::RunPhaseJob::PHASE_HANDLERS["building"]
    Autonomous::RunPhaseJob::PHASE_HANDLERS["building"] = retrying_handler
    Autonomous::RunPhaseJob.perform_now(build.id)

    assert build.reload.blocked?
  ensure
    Autonomous::RunPhaseJob::PHASE_HANDLERS["building"] = original_handler
  end

  test "a missing build is a no-op rather than an error" do
    assert_nothing_raised { Autonomous::RunPhaseJob.perform_now(-1) }
  end

  test "a phase that returns :loop_milestone jumps back to building and clears current_milestone, without pausing" do
    milestone = milestones(:authentication)
    build = projects(:public_website).create_autonomous_build!(state: :saving_step, current_milestone: milestone, current_phase_attempt: 1)
    looping_handler = Class.new { def initialize(_build) = nil; def call = :loop_milestone }
    original_handler = Autonomous::RunPhaseJob::PHASE_HANDLERS["saving_step"]
    Autonomous::RunPhaseJob::PHASE_HANDLERS["saving_step"] = looping_handler

    assert_enqueued_with(job: Autonomous::RunPhaseJob, args: [ build.id ]) do
      Autonomous::RunPhaseJob.perform_now(build.id)
    end

    build.reload
    assert build.building?
    assert_nil build.current_milestone_id
    assert_equal 0, build.current_phase_attempt
  ensure
    Autonomous::RunPhaseJob::PHASE_HANDLERS["saving_step"] = original_handler
  end

  test "blocks a budgeted phase once spend meets the budget, without invoking its handler" do
    build = projects(:public_website).create_autonomous_build!(state: :building, budget_cents: 60_00, spent_cents: 60_00)
    invoked = false
    handler = Class.new do
      define_method(:initialize) { |_build| }
      define_method(:call) { invoked = true; :advance }
    end
    original_handler = Autonomous::RunPhaseJob::PHASE_HANDLERS["building"]
    Autonomous::RunPhaseJob::PHASE_HANDLERS["building"] = handler

    Autonomous::RunPhaseJob.perform_now(build.id)

    assert_not invoked
    build.reload
    assert build.blocked?
    assert_equal "budget_exhausted", build.blocked_reason
  ensure
    Autonomous::RunPhaseJob::PHASE_HANDLERS["building"] = original_handler
  end

  test "does not budget-block a non-budgeted state even with an exhausted budget" do
    build = projects(:public_website).create_autonomous_build!(state: :deploying, budget_cents: 60_00, spent_cents: 60_00)
    handler = Class.new { def initialize(_build) = nil; def call = :advance }
    original_handler = Autonomous::RunPhaseJob::PHASE_HANDLERS["deploying"]
    Autonomous::RunPhaseJob::PHASE_HANDLERS["deploying"] = handler

    Autonomous::RunPhaseJob.perform_now(build.id)

    assert_not build.reload.blocked?
  ensure
    Autonomous::RunPhaseJob::PHASE_HANDLERS["deploying"] = original_handler
  end

  test "a budgeted phase proceeds normally when no budget has been set" do
    build = projects(:public_website).create_autonomous_build!(state: :building, spent_cents: 1_000_00)
    handler = Class.new { def initialize(_build) = nil; def call = :advance }
    original_handler = Autonomous::RunPhaseJob::PHASE_HANDLERS["building"]
    Autonomous::RunPhaseJob::PHASE_HANDLERS["building"] = handler

    Autonomous::RunPhaseJob.perform_now(build.id)

    assert_not build.reload.blocked?
  ensure
    Autonomous::RunPhaseJob::PHASE_HANDLERS["building"] = original_handler
  end

  test "a fix-rebuild skips sample-experience/presentation/deploying and advances straight to final_verification" do
    milestone = milestones(:authentication)
    build = projects(:public_website).create_autonomous_build!(state: :saving_step, current_milestone: milestone, metadata: { "fix_rebuild" => true })
    handler = Class.new { def initialize(_build) = nil; def call = :advance }
    original_handler = Autonomous::RunPhaseJob::PHASE_HANDLERS["saving_step"]
    Autonomous::RunPhaseJob::PHASE_HANDLERS["saving_step"] = handler

    Autonomous::RunPhaseJob.perform_now(build.id)

    assert build.reload.final_verification?
  ensure
    Autonomous::RunPhaseJob::PHASE_HANDLERS["saving_step"] = original_handler
  end

  test "a normal (non-fix-rebuild) build does not skip sample-experience/presentation/deploying" do
    build = projects(:public_website).create_autonomous_build!(state: :saving_step, current_milestone: milestones(:authentication))
    handler = Class.new { def initialize(_build) = nil; def call = :advance }
    original_handler = Autonomous::RunPhaseJob::PHASE_HANDLERS["saving_step"]
    Autonomous::RunPhaseJob::PHASE_HANDLERS["saving_step"] = handler

    Autonomous::RunPhaseJob.perform_now(build.id)

    assert build.reload.preparing_sample_experience?
  ensure
    Autonomous::RunPhaseJob::PHASE_HANDLERS["saving_step"] = original_handler
  end
end
