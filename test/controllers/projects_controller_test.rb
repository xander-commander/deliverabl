require "test_helper"

class ProjectsControllerTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  test "creator can create a project" do
    sign_in users(:one)
    assert_difference("Project.count", 1) do
      post projects_url, params: { project: { name: "Mobile App", client_name: "Northstar", source_type: "organic", role_type: "developer", billing_type: "hourly", hourly_rate: 125, deadline: "2026-11-01", visibility: "public_link" } }
    end
    assert_redirected_to project_url(Project.order(:created_at).last)
  end

  test "creator sees project workspace" do
    sign_in users(:one)
    get project_url(projects(:public_website))
    assert_response :success
    assert_select "h1", "Website Refresh"
    assert_select "a", "View as client ↗"
    assert_select "h2", "Project setup"
    assert_select "input[aria-label='Hours worked']"
  end

  test "client accounts cannot create projects" do
    sign_in users(:two)
    get new_project_url
    assert_redirected_to dashboard_url
  end

  test "public project is available without an account" do
    get client_project_url(projects(:public_website).share_token)
    assert_response :success
    assert_select "h1", "Website Refresh"
    assert_select "body", text: /Read-only view/
    assert_select "a", text: /Back/
    assert_select "section[aria-label='Milestone progress tracker']"
    assert_select "section[aria-label='Milestone progress tracker']", count: 1
    assert_select "body", text: /Milestone 1/
    assert_select "body", text: /Foundation and repository are ready/
  end

  test "private project requires the matching client account" do
    get client_project_url(projects(:private_app).share_token)
    assert_response :unauthorized
    assert_select "h1", "Secret App"
    sign_in users(:two)
    get client_project_url(projects(:private_app).share_token)
    assert_response :success
  end

  test "creator can send a private invitation" do
    sign_in users(:one)
    assert_enqueued_emails 1 do
      post send_to_client_project_url(projects(:public_website)), params: { client_email: "new-client@example.com" }
    end
    assert_redirected_to project_url(projects(:public_website))
    assert projects(:public_website).reload.private_project?
    assert_equal "new-client@example.com", projects(:public_website).client_email
  end

  test "copying workflow can mark a public project as shared" do
    sign_in users(:one)
    project = projects(:public_website)
    assert_nil project.last_shared_at

    post mark_shared_project_url(project)

    assert_response :no_content
    assert project.reload.last_shared_at.present?
  end

  test "creator sees continuation prompt after sharing and two completed milestones" do
    sign_in users(:one)
    project = projects(:public_website)
    project.milestones.create!(name: "Second completed step", status: :completed, position: 3)
    project.touch(:last_shared_at)

    get project_url(project)

    assert_response :success
    assert_select "section[aria-label='Continue with ProjectTracker']"
    assert_select "a", text: "Continue this project"
  end

  test "invited visitor can create a client-only account" do
    project = projects(:private_app)
    project.update!(client_email: "invited@example.com")

    assert_difference("User.client.count", 1) do
      post client_project_signup_url(project.share_token), params: {
        user: {
          email: "invited@example.com",
          password: "password",
          password_confirmation: "password"
        }
      }
    end

    assert_redirected_to client_project_url(project.share_token)
    client = User.find_by!(email: "invited@example.com")
    assert client.client?
    assert client.full_name.blank?
  end
end
