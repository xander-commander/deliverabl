module Admin
  class DashboardController < BaseController
    def index
      @privacy_mode = PrivacyMode.enabled?
      @stats = {
        users: User.where(demo_account: false).count,
        creators: User.where(demo_account: false).joins(:projects).distinct.count,
        invitees: User.where(demo_account: false).joins(:project_memberships).distinct.count,
        invitees_who_created: User.where(demo_account: false).joins(:project_memberships, :projects).distinct.count,
        user_projects: Project.joins(:creator).where(users: { role: :member, demo_account: false }).count,
        projects_sent: Project.where.not(creator_id: User.where(demo_account: true).select(:id)).where.not(last_shared_at: nil).count
      }
      @feedbacks = Feedback.includes(:user).order(created_at: :desc)
      @projects = current_user.projects
        .includes(:creator, milestones: :milestone_items).order(updated_at: :desc)
      @project_progress = @projects.to_h { |project| [ project.id, project.progress_percentage ] }
    end
  end
end
