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
end
