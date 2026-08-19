module Admin
  class DashboardController < BaseController
    def index
      @privacy_mode = PrivacyMode.enabled?
      @stats = {
        users: User.count,
        creators: User.joins(:projects).distinct.count,
        invitees: User.joins(:project_memberships).distinct.count,
        invitees_who_created: User.joins(:project_memberships, :projects).distinct.count,
        user_projects: Project.joins(:creator).where(users: { role: :member }).count,
        projects_sent: Project.where.not(last_shared_at: nil).count
      }
      @feedbacks = Feedback.includes(:user).order(created_at: :desc)
      @projects = current_user.projects
        .includes(:creator, milestones: :milestone_items).order(updated_at: :desc)
      @project_progress = @projects.to_h { |project| [ project.id, project.progress_percentage ] }
    end
  end
end
