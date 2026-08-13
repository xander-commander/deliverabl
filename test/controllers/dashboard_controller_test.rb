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

    get dashboard_url

    assert_response :success
    assert_select "h2", text: "Completed projects"
    assert_select "article", text: /Website Refresh.*Completed/m
  end

  test "shows clickable project counts and separates owned from shared projects" do
    sign_in users(:two)
    users(:two).projects.create!(name: "My project", project_kind: :personal_project)

    get dashboard_url

    assert_response :success
    assert_select "a[href='#active-projects']", text: /Active projects.*1/m
    assert_select "a[href='#completed-projects']", text: /Completed projects.*0/m
    assert_select "a[href='#shared-with-you']", text: /Projects shared with you.*2/m
    assert_select "#active-projects", text: /My project/
    assert_select "#shared-with-you", text: /Website Refresh.*Secret App/m
    assert_select "#shared-with-you a[href='#{client_project_path(projects(:public_website).share_token)}']", text: "View updates"
  end

  test "shows current job postings in the applicant projects section" do
    sign_in users(:one)
    job = users(:one).projects.create!(
      name: "Mid-level software engineer",
      company_name: "Acme Studio",
      project_kind: :job_posting,
      enrollment_deadline: Date.new(2026, 10, 2)
    )

    get dashboard_url

    assert_response :success
    assert_select "a[href='#applicant-projects']", text: /Current applicant projects.*1/m
    assert_select "#applicant-projects", text: /Acme Studio.*Mid-level software engineer.*0 applicants.*October 02, 2026/m
    assert_select "#applicant-projects a[href='#{friendly_project_path(job.creator.username, job.slug)}']", text: /Review applicants/
  end
end
