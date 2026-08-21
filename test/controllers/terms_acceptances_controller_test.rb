require "test_helper"

class TermsAcceptancesControllerTest < ActionDispatch::IntegrationTest
  test "requires authentication" do
    post terms_acceptances_path, params: { kind: "terms_and_privacy" }

    assert_redirected_to new_user_session_path
  end

  test "records acceptance for the current user and redirects to the given return_to" do
    sign_in users(:one)

    post terms_acceptances_path, params: { kind: "terms_and_privacy", return_to: terms_review_path }

    assert_redirected_to terms_review_path
    assert users(:one).terms_acceptances.exists?(kind: "terms_and_privacy")
  end

  test "rejects an unknown kind" do
    sign_in users(:one)

    post terms_acceptances_path, params: { kind: "not_a_real_policy" }

    assert_response :bad_request
  end

  test "ignores an off-site return_to and falls back to root" do
    sign_in users(:one)

    post terms_acceptances_path, params: { kind: "terms_and_privacy", return_to: "https://evil.example.com" }

    assert_redirected_to root_path
  end

  test "ignores a protocol-relative return_to" do
    sign_in users(:one)

    post terms_acceptances_path, params: { kind: "terms_and_privacy", return_to: "//evil.example.com" }

    assert_redirected_to root_path
  end
end
