class MilestoneImplementationPromptsController < ApplicationController
  before_action :authenticate_user!
  before_action :set_project_and_milestone
  before_action :require_editor!, only: :create

  def show
    @generation = prompt_generations.find { |generation| generation.id == params[:generation_id].to_i } if params[:generation_id].present?
    @generation ||= prompt_generations.first
    redirect_to project_location, alert: "Generate an implementation prompt for this milestone first." unless @generation
  end

  def create
    result = Ai::GenerateMilestoneImplementationPrompt.new(
      project: @project,
      milestone: @milestone,
      user: current_user,
      client: Rails.application.config.x.ai.client_factory.call
    ).call
    redirect_to project_milestone_implementation_prompt_path(@project, @milestone, generation_id: result.fetch(:generation_id)), notice: "Implementation prompt ready to review and copy."
  rescue Ai::Error => error
    redirect_to project_location, alert: "We couldn't generate that implementation prompt. #{error.message} You can try again."
  end

  private

  def set_project_and_milestone
    @project = current_user.accessible_projects.find(params[:project_id])
    @milestone = @project.milestones.includes(:milestone_items).find(params[:milestone_id])
  end

  def require_editor!
    return if @project.creator == current_user || @project.collaborator?(current_user)

    redirect_to project_location, alert: "You have view-only access to this project."
  end

  def prompt_generations
    @project.ai_generations.succeeded.milestone_implementation_prompt
      .select { |generation| generation.request_payload["milestone_id"].to_i == @milestone.id }
      .sort_by(&:generated_at).reverse
  end

  def project_location
    friendly_project_path(@project.creator.username, @project.slug, open_milestone: @milestone.id)
  end
end
