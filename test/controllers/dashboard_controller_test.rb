require "test_helper"

class DashboardControllerTest < ActionDispatch::IntegrationTest
  test "redirects guests to login" do
    get dashboard_url
    assert_redirected_to new_user_session_url
  end

  test "shows dashboard to signed-in users" do
    sign_in users(:one)

    get dashboard_url
    assert_response :success
    assert_select "h1", text: "Projects"
    assert_select "a", text: "Edit profile", minimum: 1
    assert_select "a[aria-label='deliverabl dashboard']"
  end

  test "shows completed projects in their own section" do
    sign_in users(:one)
    project = projects(:public_website)
    project.milestones.update_all(status: Milestone.statuses[:completed])
    MilestoneItem.where(milestone_id: project.milestone_ids).update_all(completed: true)

    get dashboard_url

    assert_response :success
    assert_select "h2", text: "Completed projects"
    assert_select "article", text: /Website Refresh.*Completed/m
  end
end
