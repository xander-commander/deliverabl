require "test_helper"

class PurchaseTest < ActiveSupport::TestCase
  test "record_consent! snapshots the current terms/refund versions and pricing at the moment of purchase" do
    project = projects(:public_website)

    purchase = Purchase.record_consent!(
      user: users(:one), project: project, kind: :build_and_subscription, amount_cents: 330_00,
      product_price_cents: 300_00, subscription_price_cents: 30_00, billing_interval: "month"
    )

    assert purchase.persisted?
    assert purchase.pending?
    assert_equal Purchase::TERMS_VERSION, purchase.terms_version
    assert_equal Purchase::REFUND_POLICY_VERSION, purchase.refund_policy_version
    assert_in_delta Time.current, purchase.consented_at, 2.seconds
    assert_equal "usd", purchase.currency
    assert_equal 300_00, purchase.product_price_cents
    assert_equal 30_00, purchase.subscription_price_cents
    assert_equal "month", purchase.billing_interval
  end

  test "requires a positive amount and a consent timestamp" do
    purchase = Purchase.new(user: users(:one), project: projects(:public_website), kind: :step, amount_cents: 0)

    assert_not purchase.valid?
    assert_includes purchase.errors[:amount_cents], "must be greater than 0"
    assert_includes purchase.errors[:consented_at], "can't be blank"
  end

  test "changing the pricing config later never rewrites an already-recorded purchase" do
    purchase = Purchase.record_consent!(user: users(:one), project: projects(:public_website), kind: :step, amount_cents: 10_00)

    original = Rails.application.config.x.pricing.step_cents
    begin
      Rails.application.config.x.pricing.step_cents = 20_00
      assert_equal 10_00, purchase.reload.amount_cents
    ensure
      Rails.application.config.x.pricing.step_cents = original
    end
  end
end
