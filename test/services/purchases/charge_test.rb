require "test_helper"

class Purchases::ChargeTest < ActiveSupport::TestCase
  FakeStripeClient = Struct.new(:session, :calls) do
    def create_build_checkout_session(**kwargs)
      self.calls ||= []
      calls << kwargs
      session
    end
  end

  test "records consent with a price/interval snapshot before starting checkout" do
    project = projects(:public_website)
    client = FakeStripeClient.new({ "id" => "cs_test_1", "url" => "https://checkout.stripe.com/cs_test_1" })

    url = Purchases::Charge.new(
      project: project, user: project.creator,
      success_url: "https://app/success", cancel_url: "https://app/cancel", client: client
    ).call

    assert_equal "https://checkout.stripe.com/cs_test_1", url

    purchase = Purchase.last
    assert purchase.build_and_subscription?
    assert_equal "cs_test_1", purchase.stripe_checkout_session_id
    assert_equal Rails.application.config.x.pricing.build_cents, purchase.product_price_cents
    assert_equal Rails.application.config.x.pricing.subscription_cents, purchase.subscription_price_cents
    assert_equal Rails.application.config.x.pricing.build_cents + Rails.application.config.x.pricing.subscription_cents, purchase.amount_cents
    assert_equal Purchase::TERMS_VERSION, purchase.terms_version
    assert_equal Purchase::REFUND_POLICY_VERSION, purchase.refund_policy_version
    assert_not_nil purchase.consented_at
  end

  test "passes the purchase and project id through Stripe metadata" do
    project = projects(:public_website)
    client = FakeStripeClient.new({ "id" => "cs_test_2", "url" => "https://checkout.stripe.com/cs_test_2" })

    Purchases::Charge.new(
      project: project, user: project.creator,
      success_url: "https://app/success", cancel_url: "https://app/cancel", client: client
    ).call

    purchase = Purchase.last
    metadata = client.calls.sole[:metadata]
    assert_equal purchase.id.to_s, metadata["purchase_id"]
    assert_equal project.id.to_s, metadata["project_id"]
  end
end
