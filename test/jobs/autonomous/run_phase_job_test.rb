require "test_helper"

class Autonomous::RunPhaseJobTest < ActiveJob::TestCase
  test "no-op phases advance one state at a time until ready" do
    # preparing_sample_experience onward has no real handler yet, so this exercises the
    # still-generic no-op chain; earlier phases (preparing/research/requirements/planning/
    # building/verifying_step/saving_step) each have their own real-phase tests.
    build = projects(:public_website).create_autonomous_build!(state: :preparing_sample_experience, phase_updated_at: Time.current)

    perform_enqueued_jobs do
      Autonomous::RunPhaseJob.perform_later(build.id)
    end

    assert build.reload.ready?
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

    Autonomous::RunPhaseJob::PHASE_HANDLERS["building"] = retrying_handler
    Autonomous::RunPhaseJob.perform_now(build.id)

    assert build.reload.blocked?
  ensure
    Autonomous::RunPhaseJob::PHASE_HANDLERS.delete("building")
  end

  test "a missing build is a no-op rather than an error" do
    assert_nothing_raised { Autonomous::RunPhaseJob.perform_now(-1) }
  end

  test "a phase that returns :loop_milestone jumps back to building and clears current_milestone, without pausing" do
    milestone = milestones(:authentication)
    build = projects(:public_website).create_autonomous_build!(state: :saving_step, current_milestone: milestone, current_phase_attempt: 1)
    looping_handler = Class.new { def initialize(_build) = nil; def call = :loop_milestone }
    Autonomous::RunPhaseJob::PHASE_HANDLERS["saving_step"] = looping_handler

    assert_enqueued_with(job: Autonomous::RunPhaseJob, args: [ build.id ]) do
      Autonomous::RunPhaseJob.perform_now(build.id)
    end

    build.reload
    assert build.building?
    assert_nil build.current_milestone_id
    assert_equal 0, build.current_phase_attempt
  ensure
    Autonomous::RunPhaseJob::PHASE_HANDLERS.delete("saving_step")
  end
end
