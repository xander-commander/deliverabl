require "test_helper"

class HireInquiriesControllerTest < ActionDispatch::IntegrationTest
  test "visitor can submit a project inquiry" do
    assert_difference("HireInquiry.count", 1) do
      post hire_inquiries_url, params: { hire_inquiry: {
        name: "Taylor Builder", email: "taylor@example.com", company: "Acme",
        work_needed: "A focused customer portal prototype", budget: "$10k–$20k", timeline: "Six weeks"
      } }
    end

    assert_redirected_to hire_url
  end

  test "hire page renders inquiry errors" do
    post hire_inquiries_url, params: { hire_inquiry: { name: "", email: "bad", work_needed: "" } }

    assert_response :unprocessable_content
    assert_select "#project-inquiry", text: /Name can't be blank.*Work needed can't be blank.*Email is invalid/m
  end
end
