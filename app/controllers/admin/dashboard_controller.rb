module Admin
  class DashboardController < BaseController
    def index
      @stats = {
        users: User.count,
        projects: Project.count,
        projects_sent: Project.where.not(last_shared_at: nil).count,
        client_accounts: User.client.count,
        personal_projects: Project.personal_project.count,
        client_projects: Project.client_project.count
      }
      @feedbacks = Feedback.includes(:user).order(created_at: :desc)
    end
  end
end
