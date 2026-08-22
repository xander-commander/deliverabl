require "test_helper"

class Admin::DashboardControllerTest < ActionDispatch::IntegrationTest
  test "admin sees product metrics and feedback" do
    sign_in users(:admin)
    get admin_root_url

    assert_response :success
    assert_select "h1", "Product pulse"
    assert_select "section[aria-label='Admin metrics'] > *", count: 3
    assert_select "a[href='#{admin_users_path}']", text: /Total users.*View users/m
    assert_select "h2", "Feedback and suggestions"
    assert_select "body", text: /milestone-specific updates/
    assert_select "textarea[name='feedback[admin_response]']", minimum: 1
    assert_select "select[name='feedback[status]'] option", text: "Resolved", minimum: 1
    assert_select "a[href='#{hire_path}']", text: "Hire Us page", minimum: 1
    assert_select "section[aria-label='Admin metrics']", text: /User-created projects/
    assert_select "section[aria-labelledby='privacy-mode-heading'] [role='switch'][aria-checked='false']"
  end

  test "admin can turn privacy mode on and off" do
    sign_in users(:admin)

    patch admin_privacy_mode_url, params: { enabled: true }
    assert_redirected_to admin_root_url
    assert SiteSetting.current.privacy_mode?

    get privacy_url
    assert_response :success
    assert_empty response.body

    patch admin_privacy_mode_url, params: { enabled: false }
    assert_redirected_to admin_root_url
    assert_not SiteSetting.current.privacy_mode?

    get privacy_url
    assert_select "h1", text: "Privacy Policy"
  end

  test "creator cannot access admin dashboard" do
    sign_in users(:one)
    get admin_root_url
    assert_redirected_to dashboard_url
  end

  test "admin login routes to admin dashboard" do
    post user_session_url, params: { user: { email: users(:admin).email, password: "password" } }
    assert_redirected_to admin_root_url
  end

  test "admin can open profile and change password fields" do
    sign_in users(:admin)
    get edit_user_registration_url

    assert_response :success
    assert_select "body", text: /Admin profile/
    assert_select "input[name='user[full_name]']"
    assert_select "input[name='user[username]']"
    assert_select "select[name='user[time_zone]']"
    assert_select "input[name='user[password]']"
  end

  test "admin can browse users and their project roles" do
    sign_in users(:admin)
    get admin_users_url

    assert_response :success
    assert_select "h1", "Users"
    assert_select "table", text: /Alex Morgan.*Project creator/m
    assert_select "table", text: /Steve Jobs.*Account only/m
    assert_select "form[action='#{admin_user_path(users(:one))}'] button", text: "Delete user"
    assert_select "form[action='#{admin_user_path(users(:admin))}']", count: 0
  end

  test "admin user directory is paginated" do
    25.times do |index|
      user = User.new(full_name: "Pagination User #{index}", username: "pagination_#{index}", email: "pagination-#{index}@example.test", password: "password123456789", time_zone: "Pacific Time (US & Canada)", terms_accepted: "1")
      user.save!
    end
    sign_in users(:admin)

    get admin_users_url
    assert_response :success
    assert_select "tbody tr", count: 25
    assert_select "nav[aria-label='User directory pagination'] a[href='#{admin_users_path(page: 2)}']", text: "Next →"

    get admin_users_url(page: 2)
    assert_response :success
    assert_select "body", text: /Page 2 of 2/
    assert_select "nav[aria-label='User directory pagination'] a[href='#{admin_users_path(page: 1)}']", text: "← Previous"
  end

  test "admin can delete a member but not an administrator" do
    member = users(:two)
    sign_in users(:admin)

    assert_difference("User.count", -1) do
      delete admin_user_url(member), params: { delete_confirmation: "DELETE" }
    end
    assert_redirected_to admin_users_url

    assert_no_difference("User.count") do
      delete admin_user_url(users(:admin)), params: { delete_confirmation: "DELETE" }
    end
    assert_redirected_to admin_users_url
  end

  test "admin can delete feedback" do
    sign_in users(:admin)
    feedback = feedbacks(:feature_request)

    assert_difference("Feedback.count", -1) do
      delete admin_feedback_url(feedback)
    end

    assert_redirected_to admin_root_url
  end

  test "admin only sees and manages admin-owned Hire Us projects" do
    admin_project = users(:admin).projects.create!(name: "Admin prototype", client_name: "Prototype")
    user_project = projects(:public_website)
    sign_in users(:admin)

    get admin_root_url

    assert_response :success
    assert_select "article", text: /Admin prototype/ do
      assert_select "a[href='#{edit_project_path(admin_project)}']", text: "Edit"
      assert_select "form[action='#{project_path(admin_project)}'] button", text: "Feature on /hire"
    end
    assert_select "article", text: /Website Refresh/, count: 0

    get edit_project_url(user_project)
    assert_response :not_found
  end

  test "user-created project metric excludes admin projects" do
    users(:admin).projects.create!(name: "Admin-only prototype", client_name: "Prototype")
    sign_in users(:admin)

    get admin_root_url

    user_project_count = Project.joins(:creator).where(users: { role: :member }).count
    assert_select "section[aria-label='Admin metrics'] article", text: /User-created projects.*#{user_project_count}/m
  end

  test "admin can delete a user project" do
    sign_in users(:admin)
    project = projects(:public_website)

    assert_difference("Project.count", -1) do
      delete project_url(project), params: { delete_confirmation: "DELETE" }
    end
    assert_redirected_to admin_root_url
  end

  test "unit economics section shows revenue, AI cost, and margin" do
    project = projects(:public_website)
    Purchase.record_consent!(user: project.creator, project: project, kind: :build_and_subscription, amount_cents: 330_00).update!(status: :paid)
    change_request = project.change_requests.create!(user: project.creator, kind: :fix, description: "Fix", status: :scoped, scope_summary: "Fix it", scoped_item_names: [ "Fix it" ])
    Purchase.record_consent!(user: project.creator, project: project, kind: :step, amount_cents: 10_00, change_request: change_request).update!(status: :paid)
    project.create_subscription!(stripe_subscription_id: "sub_econ_1", status: :active)
    project.ai_generations.create!(user: project.creator, feature: :additional_milestone, status: :succeeded, generated_at: Time.current, cost_cents: 40_00)
    project.create_autonomous_build!(state: :blocked, blocked_reason: "budget_exhausted", budget_cents: 60_00, spent_cents: 60_00)
    sign_in users(:admin)

    get admin_root_url

    assert_response :success
    assert_select "h2", "Revenue vs. AI cost"
    assert_select "section[aria-labelledby='business-heading']", text: /\$340\.00/
    assert_select "section[aria-labelledby='business-heading']", text: /\$40\.00/
    assert_select "section[aria-labelledby='business-heading']", text: /\$300\.00/
    assert_select "section[aria-labelledby='business-heading']", text: /Blocked on budget.*1/m
    assert_select "section[aria-labelledby='business-heading']", text: /Fix\/feature requests by status/
  end

  test "admin can update feedback status and respond to the user" do
    sign_in users(:admin)
    feedback = feedbacks(:feature_request)

    patch admin_feedback_url(feedback), params: {
      feedback: { status: "feedback_appreciated", admin_response: "Thanks—this would make the workflow better." }
    }

    assert_redirected_to admin_root_url
    feedback.reload
    assert feedback.feedback_appreciated?
    assert_equal "Thanks—this would make the workflow better.", feedback.admin_response
  end
end
