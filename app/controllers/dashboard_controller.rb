class DashboardController < ApplicationController
  before_action :authenticate_user!

  def index
    if current_user.admin?
      redirect_to admin_root_path
      return
    end

    @created_projects = current_user.projects.includes(:project_applications, milestones: :milestone_items).order(updated_at: :desc).to_a
    @shared_projects = current_user.shared_projects.includes(milestones: :milestone_items).order(updated_at: :desc).to_a
    @project_progress = (@created_projects + @shared_projects).to_h { |project| [ project.id, project.progress_percentage ] }
    @completed_projects, @active_projects = @created_projects.partition { |project| @project_progress.fetch(project.id) == 100 }
    @applicant_projects = @created_projects.select(&:take_home_project?)
    @student_projects = @created_projects.select(&:education_project?)
  end
end
