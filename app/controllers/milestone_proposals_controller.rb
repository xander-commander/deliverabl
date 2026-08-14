class MilestoneProposalsController < ApplicationController
  before_action :authenticate_user!
  before_action :set_project

  def create
    @proposal_kind = params[:source] == "project" ? :additional_milestone : :saved_notes
    @proposal = proposal_generator.call
    render :review
  rescue Ai::Error => error
    redirect_to project_location, alert: error.message
  end

  def apply
    @proposal_kind = params.dig(:proposal, :kind) == "additional_milestone" ? :additional_milestone : :saved_notes
    @proposal = normalize_proposal(proposal_params.to_h.deep_symbolize_keys)
    Ai::ApplyMilestoneProposal.new(project: @project, proposal: @proposal).call
    @project.record_activity(current_user, "applied", "AI milestone proposal")
    notice = @proposal_kind == :additional_milestone ? "New milestone added. You can keep editing it anytime." : "Milestone proposal applied. Your saved notes are unchanged."
    redirect_to project_location, notice: notice
  rescue Ai::Error, ActiveRecord::RecordInvalid, ActiveRecord::RecordNotFound => error
    flash.now[:alert] = error.is_a?(ActiveRecord::RecordNotFound) ? "A selected milestone is not part of this project." : error.message
    render :review, status: :unprocessable_content
  end

  private

  def ai_client
    Rails.application.config.x.ai.client_factory.call(feature: @proposal_kind == :additional_milestone ? :additional_milestone : :milestone_proposal)
  end

  def proposal_generator
    generator = @proposal_kind == :additional_milestone ? Ai::GenerateAdditionalMilestone : Ai::GenerateMilestoneProposal
    generator.new(project: @project, user: current_user, client: ai_client)
  end

  def set_project
    @project = current_user.accessible_projects.find(params[:project_id])
    return if @project.creator == current_user || @project.collaborator?(current_user)

    redirect_to project_location, alert: "You have view-only access to this project."
  end

  def proposal_params
    params.require(:proposal).permit(
      existing_milestone_suggestions: [ :milestone_id, :milestone_name, items: [ :name ] ],
      new_milestones: [ :name, items: [ :name ] ]
    )
  end

  def normalize_proposal(proposal)
    proposal[:existing_milestone_suggestions] = collection(proposal[:existing_milestone_suggestions]).map do |suggestion|
      suggestion[:items] = collection(suggestion[:items])
      suggestion
    end
    proposal[:new_milestones] = collection(proposal[:new_milestones]).map do |milestone|
      milestone[:items] = collection(milestone[:items])
      milestone
    end
    proposal
  end

  def collection(value)
    value.is_a?(Hash) ? value.values : Array(value)
  end

  def project_location
    friendly_project_path(@project.creator.username, @project.slug)
  end
end
