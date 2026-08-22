module Admin
  class DashboardController < BaseController
    def index
      @privacy_mode = PrivacyMode.enabled?
      @stats = {
        users: User.count,
        creators: User.joins(:projects).distinct.count,
        user_projects: Project.joins(:creator).where(users: { role: :member }).count
      }
      @feedbacks = Feedback.includes(:user).order(created_at: :desc)
      @projects = current_user.projects
        .includes(:creator, milestones: :milestone_items).order(updated_at: :desc)
      @project_progress = @projects.to_h { |project| [ project.id, project.progress_percentage ] }
      @business = business_stats
    end

    private

    # Revenue vs. Deliverabl's own AI compute cost, plus the usage signals that
    # explain them — never shown to customers, purely for tracking whether the
    # flat per-build/per-Step pricing is actually sustainable.
    def business_stats
      build_revenue_cents = Purchase.paid.build_and_subscription.sum(:amount_cents)
      step_revenue_cents = Purchase.paid.step.sum(:amount_cents)
      ai_cost_cents = AiGeneration.succeeded.sum(:cost_cents)
      revenue_cents = build_revenue_cents + step_revenue_cents

      {
        revenue_cents: revenue_cents,
        build_revenue_cents: build_revenue_cents,
        step_revenue_cents: step_revenue_cents,
        ai_cost_cents: ai_cost_cents,
        margin_cents: revenue_cents - ai_cost_cents,
        active_subscriptions: Subscription.active.count,
        canceled_subscriptions: Subscription.canceled.count,
        monthly_recurring_revenue_cents: Subscription.active.count * Rails.application.config.x.pricing.subscription_cents,
        budget_exhausted_builds: AutonomousBuild.where(blocked_reason: "budget_exhausted").count,
        builds_near_budget: AutonomousBuild.where.not(budget_cents: nil).where("spent_cents >= budget_cents * 0.75").count,
        builds_by_state: AutonomousBuild.group(:state).count,
        change_requests_by_status: ChangeRequest.group(:status).count,
        autonomous_projects: Project.where(autonomous_build_enabled: true).count
      }
    end
  end
end
