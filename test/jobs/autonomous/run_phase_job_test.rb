require "test_helper"

class Autonomous::RunPhaseJobTest < ActiveJob::TestCase
  test "no-op phases advance one state at a time until ready" do
    build = projects(:public_website).create_autonomous_build!(state: :preparing, phase_updated_at: Time.current)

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
