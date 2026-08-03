class DashboardController < ApplicationController
  before_action :authenticate_user!

  def index
    @projects = current_user.accessible_projects.includes(:milestones).order(updated_at: :desc)
  end
end
