module Purchases
  # Records checkout consent (Purchase.record_consent!, which is also the
  # legally-required disclosure snapshot — see Purchase) and starts a Stripe
  # Checkout Session for the combined one-time build charge + recurring
  # subscription. Never touches the autonomous build itself — that only
  # advances once the `checkout.session.completed` webhook confirms payment
  # (see StripeWebhooksController), so a customer who abandons checkout never
  # triggers any paid AI work.
  class Charge
    def initialize(project:, user:, success_url:, cancel_url:, client: Stripe::Client.new)
      @project = project
      @user = user
      @success_url = success_url
      @cancel_url = cancel_url
      @client = client
    end

    def call
      pricing = Rails.application.config.x.pricing
      purchase = Purchase.record_consent!(
        user: @user, project: @project, kind: :build_and_subscription,
        amount_cents: pricing.build_cents + pricing.subscription_cents,
        currency: pricing.currency,
        product_price_cents: pricing.build_cents,
        subscription_price_cents: pricing.subscription_cents,
        billing_interval: pricing.billing_interval
      )

      session = @client.create_build_checkout_session(
        customer_email: @user.email,
        success_url: @success_url,
        cancel_url: @cancel_url,
        product_name: "Deliverabl build — #{@project.name}",
        product_amount_cents: pricing.build_cents,
        subscription_name: "Deliverabl platform access",
        subscription_amount_cents: pricing.subscription_cents,
        interval: pricing.billing_interval,
        currency: pricing.currency,
        metadata: { "purchase_id" => purchase.id.to_s, "project_id" => @project.id.to_s }
      )
      purchase.update!(stripe_checkout_session_id: session.fetch("id"))
      session.fetch("url")
    end
  end
end
