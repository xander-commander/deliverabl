require "test_helper"

class SubscriptionTest < ActiveSupport::TestCase
  test "an active subscription is usable" do
    subscription = Subscription.create!(project: projects(:public_website), stripe_subscription_id: "sub_1", status: :active)

    assert subscription.usable?
  end

  test "a canceled subscription remains usable through the end of its already-paid period" do
    subscription = Subscription.create!(
      project: projects(:public_website), stripe_subscription_id: "sub_2", status: :canceled,
      canceled_at: Time.current, current_period_end: 3.days.from_now
    )

    assert subscription.usable?
  end

  test "a canceled subscription past its period end is not usable" do
    subscription = Subscription.create!(
      project: projects(:public_website), stripe_subscription_id: "sub_3", status: :canceled,
      canceled_at: 40.days.ago, current_period_end: 10.days.ago
    )

    assert_not subscription.usable?
  end

  test "requires a unique stripe_subscription_id" do
    Subscription.create!(project: projects(:public_website), stripe_subscription_id: "sub_dup", status: :active)
    duplicate = Subscription.new(project: projects(:private_app), stripe_subscription_id: "sub_dup", status: :active)

    assert_not duplicate.valid?
  end
end
