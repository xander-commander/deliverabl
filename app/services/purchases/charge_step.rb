module Purchases
  # Records checkout consent for one approved $10 Step (see Purchase, which
  # doubles as the disclosure snapshot) and starts a one-time Stripe Checkout
  # Session. The change request's milestone/build are only touched once
  # checkout.session.completed confirms payment — see StripeWebhooksController.
  class ChargeStep
    def initialize(change_request:, success_url:, cancel_url:, client: Stripe::Client.new)
      @change_request = change_request
      @success_url = success_url
      @cancel_url = cancel_url
      @client = client
    end

    def call
      pricing = Rails.application.config.x.pricing
      purchase = Purchase.record_consent!(
        user: @change_request.user, project: @change_request.project, kind: :step,
        amount_cents: pricing.step_cents, currency: pricing.currency,
        product_price_cents: pricing.step_cents, change_request: @change_request
      )

      session = @client.create_step_checkout_session(
        customer_email: @change_request.user.email,
        success_url: @success_url,
        cancel_url: @cancel_url,
        product_name: "Deliverabl fix — #{@change_request.scope_summary.presence || @change_request.description.truncate(80)}",
        amount_cents: pricing.step_cents,
        currency: pricing.currency,
        metadata: { "purchase_id" => purchase.id.to_s, "change_request_id" => @change_request.id.to_s }
      )
      purchase.update!(stripe_checkout_session_id: session.fetch("id"))
      session.fetch("url")
    end
  end
end
