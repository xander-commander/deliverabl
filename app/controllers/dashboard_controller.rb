class DashboardController < ApplicationController
  before_action :authenticate_user!

  def index
    if current_user.admin?
      redirect_to admin_root_path
      return
    end

    sync_signalnest_demo_name
    @created_projects = current_user.projects.includes(:project_applications, milestones: :milestone_items).order(updated_at: :desc).to_a
    @shared_projects = current_user.shared_projects.includes(milestones: :milestone_items).order(updated_at: :desc).to_a
    @project_progress = (@created_projects + @shared_projects).to_h { |project| [ project.id, project.progress_percentage ] }
    @completed_projects, @active_projects = @created_projects.partition { |project| @project_progress.fetch(project.id) == 100 }
    @applicant_projects = @created_projects.select(&:take_home_project?)
  end

  private

  def sync_signalnest_demo_name
    return unless current_user.demo_account?

    project = current_user.projects.personal_project.find_by(name: "Launch my SaaS")
    return unless project

    project.update_column(:name, "SignalNest")
    project.project_activities.where(action: "created", subject: "project", detail: "Launch my SaaS").update_all(detail: "SignalNest", updated_at: Time.current)
  end
end
