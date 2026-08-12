require "test_helper"

class FeedbacksControllerTest < ActionDispatch::IntegrationTest
  test "signed-in user can send feedback" do
    sign_in users(:one)

    assert_difference("Feedback.count", 1) do
      post requests_url, params: { feedback: { category: "feedback", message: "Add weekly summary emails." } }
    end

    assert_redirected_to requests_url
    assert_equal users(:one), Feedback.order(:created_at).last.user
  end

  test "invalid request keeps the selected category and shows its errors" do
    sign_in users(:one)

    post requests_url, params: { feedback: { category: "support", message: "" } }

    assert_response :unprocessable_content
    assert_select "h1", "How can I help?"
    assert_select "body", text: /Message can't be blank/
  end

  test "contact menu offers feedback feature requests support and submission history" do
    sign_in users(:one)
    get dashboard_url

    assert_select "summary", text: "Contact"
    assert_select "a[href='#{new_request_path(category: :feedback)}']", text: "Add feedback"
    assert_select "a[href='#{new_request_path(category: :suggestion)}']", text: "Request a feature"
    assert_select "a[href='#{new_request_path(category: :support)}']", text: "Request support"
    assert_select "a[href='#{requests_path}']", text: "View my requests"
  end

  test "new request asks the user to choose a message type" do
    sign_in users(:one)
    get new_request_url

    assert_response :success
    assert_select "h1", "What do you need?"
    assert_select "[data-testid='request-category-picker'] a", count: 3
    assert_select "form[action='#{requests_path}']", count: 0
  end

  test "signed-in user can request a feature" do
    sign_in users(:one)
    get new_request_url(category: :suggestion)

    assert_response :success
    assert_select "h1", "What should deliverabl do next?"
    assert_select "textarea[name='feedback[message]'][placeholder*='make my work easier']"

    assert_difference("Feedback.suggestion.count", 1) do
      post requests_url, params: { feedback: { category: "suggestion", message: "Add calendar view." } }
    end
  end

  test "user sees only their submissions with statuses and admin responses" do
    feedbacks(:feature_request).update!(status: :resolved, admin_response: "This is now available.")
    sign_in users(:one)

    get requests_url

    assert_response :success
    assert_select "h1", "Your requests"
    assert_select "[data-testid='user-feedback']", count: users(:one).feedbacks.count
    assert_select "[data-testid='user-feedback']", text: /Resolved.*Let clients subscribe.*Response from Xander.*This is now available/m
    assert_select "body", text: /private project view is easy/, count: 0
  end


  test "signed-in user can request support" do
    sign_in users(:one)
    get new_request_url(category: :support)
    assert_response :success
    assert_select "h1", "How can I help?"

    assert_difference("Feedback.support.count", 1) do
      post requests_url, params: { feedback: { category: "support", message: "I need help inviting a collaborator." } }
    end
  end

  test "guest cannot open suggestion form" do
    get new_request_url
    assert_redirected_to new_user_session_url
  end

  test "guest cannot view submission history" do
    get requests_url
    assert_redirected_to new_user_session_url
  end
end
