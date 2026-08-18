class MilestoneProposalsController < ApplicationController
  before_action :authenticate_user!
  before_action :set_project

  def create
    @proposal_kind = params[:source] == "project" ? :additional_milestone : :saved_notes
    @proposal = proposal_generator.call
    load_regeneration_context
    render :review
  rescue Ai::Error => error
    redirect_to project_location, alert: error.message
  end

  def apply
    @proposal_kind = params.dig(:proposal, :kind) == "additional_milestone" ? :additional_milestone : :saved_notes
    @proposal = normalize_proposal(proposal_params.to_h.deep_symbolize_keys)
    generation = generation_to_apply(@proposal[:generation_id])
    Project.transaction do
      Ai::ApplyMilestoneProposal.new(project: @project, proposal: @proposal).call
      generation&.update!(applied_at: Time.current)
    end
    @project.record_activity(current_user, "applied", "generated milestone proposal")
    notice = @proposal_kind == :additional_milestone ? "New milestone added. You can keep editing it anytime." : "Milestone proposal applied. Your selected notes and documents are unchanged."
    redirect_to project_location, notice: notice
  rescue Ai::Error, ActiveRecord::RecordInvalid, ActiveRecord::RecordNotFound => error
    flash.now[:alert] = error.is_a?(ActiveRecord::RecordNotFound) ? "A selected milestone is not part of this project." : error.message
    load_regeneration_context
    render :review, status: :unprocessable_content
  end

  private

  def ai_client
    Rails.application.config.x.ai.client_factory.call
  end

  def proposal_generator
    if @proposal_kind == :additional_milestone
      Ai::GenerateAdditionalMilestone.new(project: @project, user: current_user, client: ai_client)
    else
      Ai::GenerateMilestoneProposal.new(
        project: @project,
        user: current_user,
        notes: selected_notes,
        documents: selected_documents,
        client: ai_client
      )
    end
  end

  def selected_notes
    requested_values = Array(params[:note_ids]).reject(&:blank?)
    return [] if requested_values.empty?

    requested_ids = requested_values.map { |value| Integer(value.to_s, 10) }
    requested_ids.uniq!

    notes = @project.project_notes.where(id: requested_ids).order(created_at: :desc).to_a
    unless notes.map(&:id).sort == requested_ids.sort
      raise Ai::Error, "One or more selected notes are not part of this project."
    end

    notes
  rescue ArgumentError
    raise Ai::Error, "One or more selected notes are not part of this project."
  end

  def selected_documents
    requested_values = Array(params[:document_ids]).reject(&:blank?)
    if requested_values.empty?
      if Array(params[:note_ids]).reject(&:blank?).empty?
        message = @project.persisted_resource_attachments.any? { |attachment| Project.supported_planning_source?(attachment) } ?
          "Select at least one saved note, document, or image to generate a milestone proposal." :
          "Select at least one saved note to generate a milestone proposal."
        raise Ai::Error, message
      end
      return []
    end

    requested_ids = requested_values.map { |value| Integer(value.to_s, 10) }.uniq
    documents = @project.persisted_resource_attachments.where(id: requested_ids).to_a
    unless documents.size == requested_ids.size && documents.all? { |document| Project.supported_planning_source?(document) }
      raise Ai::Error, "One or more selected planning sources are not part of this project."
    end

    requested_ids.map { |id| documents.find { |document| document.id == id } }
  rescue ArgumentError
    raise Ai::Error, "One or more selected planning sources are not part of this project."
  end

  def set_project
    @project = current_user.accessible_projects.find(params[:project_id])
    return if @project.creator == current_user || @project.collaborator?(current_user)

    redirect_to project_location, alert: "You have view-only access to this project."
  end

  def proposal_params
    params.require(:proposal).permit(
      :generation_id,
      existing_milestone_suggestions: [ :milestone_id, :milestone_name, :change_kind,
        items: [ :name, :source_references_json, :operation, :target_item_id, :target_milestone_id, :merge_target_name, :changes ] ],
      new_milestones: [ :name, :change_kind, :operation, :target_milestone_id,
        items: [ :name, :source_references_json, :operation, :target_item_id, :target_milestone_id, :merge_target_name, :changes ] ]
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

  def generation_to_apply(generation_id)
    return if generation_id.blank?

    @project.ai_generations.succeeded.find(generation_id)
  end

  def load_regeneration_context
    return if @proposal_kind == :additional_milestone

    generation = @project.ai_generations.succeeded.find_by(id: @proposal[:generation_id])
    @regeneration_note_ids = Array(generation&.source_note_ids)
    @regeneration_document_ids = Array(generation&.source_document_ids)
  end

  def project_location
    friendly_project_path(@project.creator.username, @project.slug)
  end
end
