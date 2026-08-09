require "test_helper"

class ProjectMembershipsControllerTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  test "creator can invite, change, and remove a co-op collaborator" do
    sign_in users(:one)
    project = users(:one).projects.create!(name: "Shared build", client_name: "Build team", project_kind: :coop_project)

    assert_enqueued_emails 1 do
      post project_project_memberships_url(project), params: { project_membership: { email: users(:two).email, role: "collaborator" } }
    end
    membership = project.project_memberships.find_by!(email: users(:two).email)
    assert membership.collaborator?

    patch project_project_membership_url(project, membership), params: { project_membership: { role: "viewer" } }
    assert membership.reload.viewer?

    assert_difference("ProjectMembership.count", -1) do
      delete project_project_membership_url(project, membership)
    end
  end

  test "rejects unknown project access levels" do
    sign_in users(:one)
    project = projects(:public_website)

    assert_no_difference("ProjectMembership.count") do
      post project_project_memberships_url(project), params: { project_membership: { email: "intruder@example.com", role: "owner" } }
    end

    assert_response :bad_request
  end
end
