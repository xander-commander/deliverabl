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

  test "shows a completed project alongside the rest with its own badge" do
    sign_in users(:one)
    project = projects(:public_website)
    project.milestones.update_all(status: Milestone.statuses[:completed])
    MilestoneItem.where(milestone_id: project.milestone_ids).update_all(completed: true)

    get dashboard_url

    assert_response :success
    assert_select "h2", text: "Your projects"
    assert_select "article", text: /Website Refresh.*Completed/m
  end

  test "a non-autonomous project shows no action badge" do
    sign_in users(:one)

    get dashboard_url

    assert_response :success
    assert_select "[data-testid='project-action-badge']", count: 0
  end

  test "an autonomous project with no build yet shows Get started" do
    sign_in users(:one)
    projects(:public_website).update!(autonomous_build_enabled: true)

    get dashboard_url

    assert_select "[data-testid='project-action-badge']", text: /Get started/
  end

  test "a build awaiting payment shows Payment needed" do
    sign_in users(:one)
    project = projects(:public_website)
    project.update!(autonomous_build_enabled: true)
    project.create_autonomous_build!(state: :planning, metadata: { "planning_applied" => true })

    get dashboard_url

    assert_select "[data-testid='project-action-badge']", text: /Payment needed/
  end

  test "a blocked build shows Needs attention" do
    sign_in users(:one)
    project = projects(:public_website)
    project.update!(autonomous_build_enabled: true)
    project.create_autonomous_build!(state: :blocked, blocked_reason: "budget_exhausted")

    get dashboard_url

    assert_select "[data-testid='project-action-badge']", text: /Needs attention/
  end

  test "a finished build with no GitHub connection shows Connect GitHub" do
    sign_in users(:one)
    project = projects(:public_website)
    project.update!(autonomous_build_enabled: true)
    project.create_autonomous_build!(state: :ready, ready_at: Time.current)

    get dashboard_url

    assert_select "[data-testid='project-action-badge']", text: /Connect GitHub/
  end

  test "a finished, fully connected build shows no badge" do
    sign_in users(:one)
    project = projects(:public_website)
    project.update!(autonomous_build_enabled: true)
    project.create_autonomous_build!(state: :ready, ready_at: Time.current)
    installation = users(:one).github_installations.create!(installation_id: 555, account_id: 1, account_login: "alex-gh", account_type: "User", repository_selection: "all", permissions: {}, user_access_token: "secret")
    project.create_github_repository!(github_installation: installation, repository_id: 999, owner: "alex-gh", name: "repo", html_url: "https://github.com/alex-gh/repo", private: true)

    get dashboard_url

    assert_select "[data-testid='project-action-badge']", count: 0
  end
end
