require "test_helper"

class Autonomous::Phases::PlanningTest < ActiveSupport::TestCase
  test "starts a roadmap generation and waits while it is pending" do
    project = projects(:public_website)
    project.resources.attach(io: StringIO.new("# Requirements"), filename: "reqs.md", content_type: "text/markdown")
    project.resources.attachments.last.update!(resource_type: "requirements")
    build = project.create_autonomous_build!(state: :planning)

    result = Autonomous::Phases::Planning.new(build).call

    assert_equal :wait, result
    assert build.reload.project_plan_generation_id.present?
    assert build.project_plan_generation.pending?
  end

  test "does not start a second generation while one is already pending" do
    project = projects(:public_website)
    project.resources.attach(io: StringIO.new("# Requirements"), filename: "reqs.md", content_type: "text/markdown")
    project.resources.attachments.last.update!(resource_type: "requirements")
    build = project.create_autonomous_build!(state: :planning)
    Autonomous::Phases::Planning.new(build).call
    generation_id = build.reload.project_plan_generation_id

    assert_equal :wait, Autonomous::Phases::Planning.new(build).call
    assert_equal generation_id, build.reload.project_plan_generation_id
  end

  test "applies the roadmap once the generation succeeds, then pauses for manual continue" do
    project = projects(:public_website)
    build = project.create_autonomous_build!(state: :planning)
    generation = project.ai_generations.create!(
      user: users(:one),
      feature: :project_plan,
      status: :succeeded,
      generated_at: Time.current,
      result_payload: { "milestones" => [ { "name" => "Autonomous milestone", "items" => [ { "name" => "First item" } ] } ] }
    )
    build.update!(project_plan_generation_id: generation.id)

    result = Autonomous::Phases::Planning.new(build).call

    assert_equal :pause, result
    assert project.milestones.exists?(name: "Autonomous milestone")
    assert generation.reload.applied_at.present?
    assert build.reload.metadata["planning_applied"]
    assert build.awaiting_continue_to_build?
  end

  test "returns advance immediately once already applied, so Continue to build just resumes the chain" do
    build = projects(:public_website).create_autonomous_build!(state: :planning, metadata: { "planning_applied" => true })

    assert_equal :advance, Autonomous::Phases::Planning.new(build).call
  end

  test "clears the stale generation reference and retries on failure" do
    project = projects(:public_website)
    build = project.create_autonomous_build!(state: :planning)
    generation = project.ai_generations.create!(user: users(:one), feature: :project_plan, status: :failed, generated_at: Time.current)
    build.update!(project_plan_generation_id: generation.id)

    result = Autonomous::Phases::Planning.new(build).call

    assert_equal :retry, result
    assert_nil build.reload.project_plan_generation_id
  end
end
