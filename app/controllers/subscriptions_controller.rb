class SubscriptionsController < ApplicationController
  before_action :authenticate_user!
  before_action :set_project

  # Self-service — reachable from the project page, no email to support
  # required. Cancels at the end of the current billing period (never
  # immediately), so the customer keeps access through what they already
  # paid for, and never affects ownership of the delivered code/repo.
  def destroy
    subscription = @project.subscription
    if subscription.blank?
      redirect_to project_path(@project), alert: "There's no active subscription on this project."
      return
    end

    response = Stripe::Client.new.cancel_subscription_at_period_end(subscription.stripe_subscription_id)
    period_end = response["current_period_end"].present? ? Time.zone.at(response["current_period_end"]) : nil
    subscription.update!(status: :canceled, canceled_at: Time.current, cancel_at_period_end: true, current_period_end: period_end)
    SubscriptionMailer.with(subscription: subscription).canceled.deliver_later

    redirect_to project_path(@project), notice: cancellation_notice(period_end)
  rescue Stripe::Client::Error => error
    redirect_to project_path(@project), alert: "We couldn't cancel your subscription: #{error.message}"
  end

  private

  def set_project
    @project = current_user.projects.find(params[:project_id])
  end

  def cancellation_notice(period_end)
    if period_end.present?
      "Your subscription is canceled. You'll keep platform access through #{period_end.to_date.to_fs(:long)}, and no further monthly charges will occur. Your code and GitHub repository remain yours either way."
    else
      "Your subscription is canceled. No further monthly charges will occur. Your code and GitHub repository remain yours either way."
    end
  end
end
