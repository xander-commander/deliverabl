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
end
