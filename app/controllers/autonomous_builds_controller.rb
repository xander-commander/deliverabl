class AutonomousBuildsController < ApplicationController
  before_action :authenticate_user!
  before_action :set_project

  def create
    Autonomous::BuildOrchestrator.start!(@project) if @project.autonomous_build.blank?
    redirect_to project_path(@project), notice: "Deliverabl is now building your application."
  end

  def status
    render partial: "autonomous_builds/status", locals: { project: @project }
  end

  private

  def set_project
    @project = current_user.projects.includes(:autonomous_build).find(params[:project_id])
  end
end
