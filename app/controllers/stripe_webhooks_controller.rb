class StripeWebhooksController < ApplicationController
  skip_forgery_protection

  def create
    event = Stripe::Client.new.construct_event(payload: request.raw_post, signature_header: request.headers["Stripe-Signature"].to_s)
    handle_checkout_completed(event["data"]["object"]) if event["type"] == "checkout.session.completed"
    head :no_content
  rescue Stripe::Client::ConfigurationError
    head :service_unavailable
  rescue Stripe::Client::SignatureVerificationError
    head :unauthorized
  end

  private

  # Only build_and_subscription is handled today — Step (fix-fee) Purchases
  # don't exist yet (that's the next phase: scoping/approving a Step before it
  # can be purchased at all), so there's nothing for a "step" Purchase to
  # match here yet.
  def handle_checkout_completed(session)
    purchase = Purchase.find_by(stripe_checkout_session_id: session["id"])
    return if purchase.blank? || purchase.paid?

    purchase.update!(status: :paid)
    return unless purchase.build_and_subscription?

    activate_subscription!(purchase.project, session["subscription"])
    start_build!(purchase.project)
  end

  def activate_subscription!(project, stripe_subscription_id)
    return if stripe_subscription_id.blank?

    project.subscription || project.create_subscription!(stripe_subscription_id: stripe_subscription_id, status: :active)
  end

  def start_build!(project)
    build = project.autonomous_build
    return if build.blank? || !build.awaiting_continue_to_build?

    build.update!(budget_cents: Rails.application.config.x.pricing.build_budget_cents)
    Autonomous::RunPhaseJob.perform_later(build.id)
  end
end
