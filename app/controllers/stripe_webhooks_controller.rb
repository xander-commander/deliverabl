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

  def handle_checkout_completed(session)
    purchase = Purchase.find_by(stripe_checkout_session_id: session["id"])
    return if purchase.blank? || purchase.paid?

    purchase.update!(status: :paid)
    if purchase.build_and_subscription?
      activate_subscription!(purchase.project, session["subscription"])
      start_build!(purchase.project)
    elsif purchase.step?
      apply_step!(purchase)
    end
    PurchaseMailer.with(purchase: purchase).receipt.deliver_later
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

  def apply_step!(purchase)
    change_request = purchase.change_request
    return if change_request.blank? || change_request.milestone.present?

    project = purchase.project
    milestone = project.milestones.create!(
      name: change_request.scope_summary.presence&.truncate(120) || change_request.description.truncate(120),
      position: project.milestones.maximum(:position).to_i + 1,
      status: :upcoming,
      change_request: change_request
    )
    item_names = change_request.scoped_item_names.presence || [ change_request.description.truncate(160) ]
    item_names.each_with_index { |name, index| milestone.milestone_items.create!(name: name, position: index + 1) }
    change_request.update!(status: :in_progress)

    build = project.autonomous_build
    return if build.blank?

    if build.ready?
      build.reopen_for_fix!(milestone)
      Autonomous::RunPhaseJob.perform_later(build.id)
    end
  end
end
