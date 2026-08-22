require "test_helper"

class TermsReviewsControllerTest < ActionDispatch::IntegrationTest
  test "an interrupted visit is remembered and offered back after completing the review" do
    user = users(:one)
    user.terms_acceptances.destroy_all
    sign_in user

    get new_project_path
    assert_redirected_to terms_review_path

    get terms_review_path
    assert_select "a", text: "Continue to Deliverabl →", count: 0

    post terms_acceptances_path, params: { kind: "terms_and_privacy", return_to: terms_review_path(anchor: "step-2") }
    post terms_acceptances_path, params: { kind: "acceptable_use_policy", return_to: terms_review_path(anchor: "continue") }

    get terms_review_path
    assert_select "a[href='#{new_project_path}']", text: "Continue to Deliverabl →"
  end

  test "falls back to the dashboard when there was nothing to return to" do
    user = users(:one)
    user.terms_acceptances.destroy_all
    sign_in user

    TermsAcceptance.kinds.keys.each { |kind| TermsAcceptance.record!(user: user, kind: kind) }

    get terms_review_path
    assert_select "a[href='#{dashboard_path}']", text: "Continue to Deliverabl →"
  end
end
