require "test_helper"

class MilestonesControllerTest < ActionDispatch::IntegrationTest
  test "creator can add and update milestone work" do
    sign_in users(:one)
    project = projects(:public_website)
    assert_difference("Milestone.count", 1) do
      post project_milestones_url(project), params: { milestone: { name: "Launch", description: "Ship it" } }
    end
    milestone = project.milestones.order(:created_at).last
    assert_difference("MilestoneItem.count", 1) do
      post project_milestone_milestone_items_url(project, milestone), params: { milestone_item: { name: "Deploy production" } }
    end
    patch project_milestone_url(project, milestone), params: { milestone: { status: "current", description: "Ready to deploy" } }
    assert_redirected_to project_url(project)
    assert milestone.reload.current?
  end
end
