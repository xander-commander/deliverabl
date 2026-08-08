module Admin
  class DashboardController < BaseController
    def index
      @stats = {
        users: User.where(demo_account: false).count,
        creators: User.where(demo_account: false).joins(:projects).distinct.count,
        invitees: User.where(demo_account: false).joins(:project_memberships).distinct.count,
        invitees_who_created: User.where(demo_account: false).joins(:project_memberships, :projects).distinct.count,
        projects: Project.count,
        projects_sent: Project.where.not(last_shared_at: nil).count,
      }
      @feedbacks = Feedback.includes(:user).order(created_at: :desc)
    end
  end
end
