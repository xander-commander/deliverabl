class ProjectPlanGenerationsController < ApplicationController
  before_action :authenticate_user!
  before_action :require_github_connection!, only: :create

  def create
    @project = current_user.projects.new(project_params)
    unless @project.save
      @project_kind_selected = true
      @ai_mode = true
      @requirements = params[:requirements]
      render "projects/new", status: :unprocessable_content
      return
    end

    @project.record_activity(current_user, "created", "project", @project.name)
    Ai::StartProjectPlanGeneration.new(project: @project, user: current_user, requirements: params[:requirements]).call
    redirect_to friendly_project_path(@project.creator.username, @project.slug), notice: "Project created. Deliverabl is building your roadmap in the background."
  rescue Ai::Error => error
    redirect_to new_project_project_plan_path(@project), alert: error.message
  end

  private

  def ai_client
    Rails.application.config.x.ai.client_factory.call
  end

  def project_params
    params.require(:project).permit(
      :name, :client_name, :source_type, :gig_platform, :role_type, :other_role,
      :deadline, :project_kind, :client_access, :resource_url, :demo_url,
      :description, :company_name, :participant_limit, :enrollment_deadline,
      :project_details_mode, :opportunity_poster
    )
  end
end
