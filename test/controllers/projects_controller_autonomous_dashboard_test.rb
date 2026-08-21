require "test_helper"

class ProjectsControllerAutonomousDashboardTest < ActionDispatch::IntegrationTest
  test "milestone editing UI is hidden and the change request panel shows once autonomous build has started" do
    project = projects(:public_website)
    project.update!(autonomous_build_enabled: true)
    project.create_autonomous_build!(state: :building)
    sign_in users(:one)

    get project_url(project)

    assert_response :success
    assert_select "[data-testid='change-request-panel']", count: 1
    assert_select "[data-testid='creator-milestone']", count: 0
    assert_select "h2", text: "Add a milestone", count: 0
    assert_select "form[action='#{project_milestone_milestone_item_path(project, milestones(:setup), milestone_items(:repository))}']", count: 0
  end

  test "milestone editing UI still shows for projects without an autonomous build" do
    project = projects(:public_website)
    sign_in users(:one)

    get project_url(project)

    assert_response :success
    assert_select "[data-testid='change-request-panel']", count: 0
    assert_select "[data-testid='creator-milestone']", minimum: 1
  end

  test "milestone editing stays hidden even after a stuck build is reset/destroyed" do
    project = projects(:public_website)
    Autonomous::BuildOrchestrator.start!(project)
    project.autonomous_build.destroy!
    sign_in users(:one)

    get project_url(project)

    assert_response :success
    assert project.reload.autonomous_build.blank?
    assert_select "[data-testid='change-request-panel']", count: 1
    assert_select "[data-testid='creator-milestone']", count: 0
  end
end
