class DashboardController < ApplicationController
  before_action :authenticate_user!

  def index
    if current_user.admin?
      redirect_to admin_root_path
      return
    end

    @created_projects = current_user.projects.includes(:milestones).order(updated_at: :desc)
    @shared_projects = current_user.shared_projects.includes(:milestones).order(updated_at: :desc)
    @completed_projects = @created_projects.select(&:complete?)
    @active_projects = @created_projects.reject(&:complete?)
  end
end
