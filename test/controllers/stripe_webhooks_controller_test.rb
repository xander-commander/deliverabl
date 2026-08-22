require "test_helper"

class StripeWebhooksControllerTest < ActionDispatch::IntegrationTest
  setup do
    @original_secret = Rails.application.config.x.stripe.webhook_secret
    Rails.application.config.x.stripe.webhook_secret = "whsec_test_123"
  end

  teardown do
    Rails.application.config.x.stripe.webhook_secret = @original_secret
  end

  test "checkout.session.completed marks the purchase paid, activates a subscription, and starts the build" do
    project = projects(:public_website)
    purchase = Purchase.record_consent!(user: project.creator, project: project, kind: :build_and_subscription, amount_cents: 330_00)
    purchase.update!(stripe_checkout_session_id: "cs_test_1")
    build = project.create_autonomous_build!(state: :planning, metadata: { "planning_applied" => true })

    perform_enqueued_jobs only: Autonomous::RunPhaseJob do
      post stripe_webhook_url, params: webhook_payload("cs_test_1", "sub_test_1"), headers: webhook_headers(webhook_payload("cs_test_1", "sub_test_1"))
    end

    assert_response :no_content
    assert purchase.reload.paid?
    assert_equal "sub_test_1", project.reload.subscription.stripe_subscription_id
    assert project.subscription.active?
    assert_equal Rails.application.config.x.pricing.build_budget_cents, build.reload.budget_cents
  end

  test "unknown checkout session is ignored" do
    payload = webhook_payload("cs_does_not_exist", "sub_x")

    post stripe_webhook_url, params: payload, headers: webhook_headers(payload)

    assert_response :no_content
  end

  test "invalid signature is rejected" do
    payload = webhook_payload("cs_test_1", "sub_test_1")

    post stripe_webhook_url, params: payload, headers: { "CONTENT_TYPE" => "application/json", "Stripe-Signature" => "t=1,v1=deadbeef" }

    assert_response :unauthorized
  end

  test "missing webhook secret returns service unavailable" do
    Rails.application.config.x.stripe.webhook_secret = nil
    payload = webhook_payload("cs_test_1", "sub_test_1")

    post stripe_webhook_url, params: payload, headers: { "CONTENT_TYPE" => "application/json", "Stripe-Signature" => "t=1,v1=deadbeef" }

    assert_response :service_unavailable
  end

  private

  def webhook_payload(session_id, subscription_id)
    JSON.generate({
      "type" => "checkout.session.completed",
      "data" => { "object" => { "id" => session_id, "subscription" => subscription_id } }
    })
  end

  def webhook_headers(payload)
    timestamp = Time.current.to_i
    signature = OpenSSL::HMAC.hexdigest("SHA256", "whsec_test_123", "#{timestamp}.#{payload}")
    { "CONTENT_TYPE" => "application/json", "Stripe-Signature" => "t=#{timestamp},v1=#{signature}" }
  end
end
