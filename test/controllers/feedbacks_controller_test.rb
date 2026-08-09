require "test_helper"

class FeedbacksControllerTest < ActionDispatch::IntegrationTest
  test "signed-in user can send feedback" do
    sign_in users(:one)

    assert_difference("Feedback.count", 1) do
      post feedbacks_url, params: { feedback: { category: "feedback", message: "Add weekly summary emails." } }
    end

    assert_redirected_to dashboard_url
    assert_equal users(:one), Feedback.order(:created_at).last.user
  end


  test "signed-in user can request support" do
    sign_in users(:one)
    get new_feedback_url(category: :support)
    assert_response :success
    assert_select "h1", "How can I help?"

    assert_difference("Feedback.support.count", 1) do
      post feedbacks_url, params: { feedback: { category: "support", message: "I need help inviting a collaborator." } }
    end
  end

  test "guest cannot open suggestion form" do
    get new_feedback_url
    assert_redirected_to new_user_session_url
  end
end
