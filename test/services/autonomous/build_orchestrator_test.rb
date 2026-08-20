require "test_helper"

class Autonomous::BuildOrchestratorTest < ActiveJob::TestCase
  test "creates an AutonomousBuild in preparing and enqueues the first phase job" do
    project = projects(:public_website)

    assert_enqueued_with(job: Autonomous::RunPhaseJob) do
      Autonomous::BuildOrchestrator.start!(project)
    end

    assert project.reload.autonomous_build.present?
    assert project.autonomous_build.preparing?
  end

  test "does not create a second AutonomousBuild for a project that already has one" do
    project = projects(:public_website)
    existing = project.create_autonomous_build!(state: :building)

    assert_no_difference -> { AutonomousBuild.count } do
      build = Autonomous::BuildOrchestrator.start!(project)
      assert_equal existing.id, build.id
    end
  end
end
