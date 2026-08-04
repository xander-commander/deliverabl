require "test_helper"

class FeedbacksControllerTest < ActionDispatch::IntegrationTest
  test "signed-in user can suggest a feature" do
    sign_in users(:one)

    assert_difference("Feedback.count", 1) do
      post feedbacks_url, params: { feedback: { category: "suggestion", message: "Add weekly summary emails." } }
    end

    assert_redirected_to dashboard_url
    assert_equal users(:one), Feedback.order(:created_at).last.user
  end

  test "guest cannot open suggestion form" do
    get new_feedback_url
    assert_redirected_to new_user_session_url
  end
end
