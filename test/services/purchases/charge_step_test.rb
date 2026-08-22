require "test_helper"

class Purchases::ChargeStepTest < ActiveSupport::TestCase
  FakeStripeClient = Struct.new(:session, :calls) do
    def create_step_checkout_session(**kwargs)
      self.calls ||= []
      calls << kwargs
      session
    end
  end

  test "records a step purchase for the flat step price and starts a one-time checkout" do
    project = projects(:public_website)
    change_request = project.change_requests.create!(user: project.creator, kind: "fix", description: "Broken link", scope_summary: "Fix the broken link", scoped_item_names: [ "Point the link at the right page" ], status: :scoped)
    client = FakeStripeClient.new({ "id" => "cs_step_1", "url" => "https://checkout.stripe.com/cs_step_1" })

    url = Purchases::ChargeStep.new(change_request: change_request, success_url: "https://app/success", cancel_url: "https://app/cancel", client: client).call

    assert_equal "https://checkout.stripe.com/cs_step_1", url
    purchase = Purchase.last
    assert purchase.step?
    assert_equal Rails.application.config.x.pricing.step_cents, purchase.amount_cents
    assert_equal change_request, purchase.change_request
    assert_equal "cs_step_1", purchase.stripe_checkout_session_id

    call = client.calls.sole
    assert_equal Rails.application.config.x.pricing.step_cents, call[:amount_cents]
    assert_equal purchase.id.to_s, call[:metadata]["purchase_id"]
    assert_equal change_request.id.to_s, call[:metadata]["change_request_id"]
  end
end
