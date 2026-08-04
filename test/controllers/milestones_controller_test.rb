require "test_helper"

class MilestonesControllerTest < ActionDispatch::IntegrationTest
  test "creator can add and update milestone work" do
    sign_in users(:one)
    project = projects(:public_website)
    assert_difference("Milestone.count", 1) do
      post project_milestones_url(project), params: { milestone: { name: "Launch", goal: "Ship it" } }
    end
    milestone = project.milestones.order(:created_at).last
    assert_difference("MilestoneItem.count", 1) do
      post project_milestone_milestone_items_url(project, milestone), params: { milestone_item: { name: "Deploy production" } }
    end
    patch project_milestone_url(project, milestone), params: { milestone: { name: "Production launch", status: "current", goal: "Ready to deploy", outcome: "Production is live" } }
    assert_redirected_to project_url(project)
    assert milestone.reload.current?
    assert_equal "Production launch", milestone.name
    assert_equal "Ready to deploy", milestone.goal
    assert_equal "Production is live", milestone.outcome
  end

  test "creator can rename a milestone deliverable" do
    sign_in users(:one)
    project = projects(:public_website)
    milestone = milestones(:authentication)
    item = milestone_items(:login)

    patch project_milestone_milestone_item_url(project, milestone, item), params: { milestone_item: { name: "Create polished landing page" } }

    assert_redirected_to project_url(project)
    assert_equal "Create polished landing page", item.reload.name
  end
end
