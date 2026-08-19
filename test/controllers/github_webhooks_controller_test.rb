require "test_helper"

class GithubWebhooksControllerTest < ActionDispatch::IntegrationTest
  setup do
    @installation = users(:one).github_installations.create!(installation_id: 123, account_id: 77, account_login: "alex-gh", account_type: "User", repository_selection: "all", permissions: {}, user_access_token: "secret")
    @original_secret = Rails.application.config.x.github.webhook_secret
    Rails.application.config.x.github.webhook_secret = "webhook-test-secret"
  end

  teardown do
    Rails.application.config.x.github.webhook_secret = @original_secret
  end

  test "verified deletion marks installation revoked and clears credentials" do
    payload = JSON.generate(action: "deleted", installation: { id: 123 })
    post github_webhook_url, params: payload, headers: webhook_headers(payload)

    assert_response :no_content
    assert_predicate @installation.reload, :revoked_at?
    assert_nil @installation.user_access_token
  end

  test "invalid signature cannot change installation" do
    payload = JSON.generate(action: "deleted", installation: { id: 123 })
    post github_webhook_url, params: payload, headers: { "CONTENT_TYPE" => "application/json", "X-GitHub-Event" => "installation", "X-Hub-Signature-256" => "sha256=invalid" }

    assert_response :unauthorized
    assert_nil @installation.reload.revoked_at
  end

  private

  def webhook_headers(payload)
    digest = OpenSSL::HMAC.hexdigest("SHA256", "webhook-test-secret", payload)
    { "CONTENT_TYPE" => "application/json", "X-GitHub-Event" => "installation", "X-Hub-Signature-256" => "sha256=#{digest}" }
  end
end
