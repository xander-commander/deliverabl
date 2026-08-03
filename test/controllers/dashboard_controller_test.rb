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
    assert_select "a", text: "Alex M.", minimum: 1
    assert_select "a[aria-label='ProjectTracker dashboard']"
  end
end
