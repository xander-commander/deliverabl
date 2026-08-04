class DashboardController < ApplicationController
  before_action :authenticate_user!

  def index
    if current_user.admin?
      redirect_to admin_root_path
      return
    end

    @projects = current_user.accessible_projects.includes(:milestones).order(updated_at: :desc)
  end
end
