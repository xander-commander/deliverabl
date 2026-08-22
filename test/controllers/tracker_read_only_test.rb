require "test_helper"

class TrackerReadOnlyTest < ActionDispatch::IntegrationTest
  test "the creator cannot toggle milestone items from the workspace once autonomous build has started" do
    project = projects(:public_website)
    project.update!(autonomous_build_enabled: true)
    project.create_autonomous_build!(state: :building)
    sign_in users(:one)

    get project_url(project)

    assert_response :success
    assert_select "form[action='#{project_milestone_milestone_item_path(project, milestones(:setup), milestone_items(:repository))}']", count: 0
  end

  test "the creator can still toggle milestone items from the workspace without an autonomous build" do
    project = projects(:public_website)
    sign_in users(:one)

    get project_url(project)

    assert_response :success
    assert_select "form[action='#{project_milestone_milestone_item_path(project, milestones(:setup), milestone_items(:repository))}']", minimum: 1
  end

  test "items stay non-toggleable on the workspace even after a stuck build is reset/destroyed" do
    project = projects(:public_website)
    Autonomous::BuildOrchestrator.start!(project)
    project.autonomous_build.destroy!
    sign_in users(:one)

    get project_url(project)

    assert_response :success
    assert project.reload.autonomous_build.blank?
    assert_select "form[action='#{project_milestone_milestone_item_path(project, milestones(:setup), milestone_items(:repository))}']", count: 0
  end
end
