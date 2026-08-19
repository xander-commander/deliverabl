class ProjectPlansController < ApplicationController
  before_action :authenticate_user!
  before_action :set_project

  def new
    load_requirements_documents
    load_roadmap_generation
  end

  def create
    documents = selected_requirements_documents
    Ai::StartProjectPlanGeneration.new(
      project: @project,
      user: current_user,
      requirements: params[:requirements],
      documents: documents
    ).call
    redirect_to friendly_project_path(@project.creator.username, @project.slug), notice: "Deliverabl is building your roadmap. You can keep working and return when it’s ready."
  rescue Ai::Error, ActiveRecord::RecordNotFound => error
    load_requirements_documents
    flash.now[:alert] = error.message
    render :new, status: :unprocessable_content
  end

  def review
    generation = @project.ai_generations.succeeded.project_plan.unapplied.find(params[:generation_id])
    @plan = generation.result_payload.deep_symbolize_keys.merge(generation_id: generation.id)
    render :review
  rescue ActiveRecord::RecordNotFound
    redirect_to friendly_project_path(@project.creator.username, @project.slug), alert: "That roadmap is not available for review."
  end

  def retry
    failed = @project.ai_generations.failed.project_plan.find(params[:generation_id])
    documents = @project.persisted_resource_attachments.where(id: Array(failed.request_payload["document_ids"]))
    notes = @project.project_notes.where(id: Array(failed.request_payload["note_ids"]))
    Ai::StartProjectPlanGeneration.new(
      project: @project,
      user: current_user,
      requirements: failed.request_payload["requirements"],
      documents: documents,
      notes: notes
    ).call
    redirect_to friendly_project_path(@project.creator.username, @project.slug), notice: "Deliverabl is building your roadmap again. You can leave this page and return later."
  rescue Ai::Error, ActiveRecord::RecordNotFound => error
    redirect_to friendly_project_path(@project.creator.username, @project.slug), alert: error.message
  end

  def regenerate
    generation = @project.ai_generations.succeeded.project_plan.unapplied.find(params[:generation_id])
    documents = @project.persisted_resource_attachments.where(id: Array(generation.request_payload["document_ids"]))
    notes = @project.project_notes.where(id: Array(generation.request_payload["note_ids"]))
    Ai::StartProjectPlanGeneration.new(
      project: @project,
      user: current_user,
      requirements: generation.request_payload["requirements"],
      documents: documents,
      notes: notes
    ).call
    redirect_to friendly_project_path(@project.creator.username, @project.slug), notice: "Deliverabl is regenerating your roadmap. You can keep working and return when it’s ready."
  rescue Ai::Error, ActiveRecord::RecordNotFound => error
    redirect_to friendly_project_path(@project.creator.username, @project.slug), alert: error.message
  end

  def status
    load_roadmap_generation
    render partial: "generation_status", locals: { project: @project, roadmap_generation: @roadmap_generation }
  end

  def upload_document
    if current_user.demo_account?
      redirect_to new_project_project_plan_path(@project), alert: "Uploads are disabled in the demo."
      return
    end

    upload = params[:requirements_document]
    if upload.blank?
      redirect_to new_project_project_plan_path(@project), alert: "Choose a PDF, CSV, or image to upload."
      return
    end

    @project.resources.attach(upload)
    if @project.save
      document = @project.resources.attachments.last
      Ai::ExtractDocumentText.new(document.blob).call if document && Project.supported_document?(document)
      redirect_to new_project_project_plan_path(@project), notice: "Project source uploaded."
    else
      redirect_to new_project_project_plan_path(@project), alert: @project.errors[:resources].to_sentence
    end
  end

  def apply
    @plan = normalize_plan(plan_params.to_h.deep_symbolize_keys)
    generation = generation_to_apply(@plan[:generation_id])
    Project.transaction do
      Ai::ApplyProjectPlan.new(project: @project, plan: @plan).call
      generation&.update!(applied_at: Time.current)
    end
    @project.record_activity(current_user, "applied", "generated project plan")
    redirect_to friendly_project_path(@project.creator.username, @project.slug), notice: "Project plan applied. You can keep editing it anytime."
  rescue Ai::Error, ActiveRecord::RecordInvalid => error
    flash.now[:alert] = error.message
    render :review, status: :unprocessable_content
  end

  private

  def ai_client
    Rails.application.config.x.ai.client_factory.call
  end

  def load_roadmap_generation
    @project.ai_generations.pending.project_plan.find_each(&:mark_stale_failed!)
    latest_generation = @project.ai_generations.project_plan.order(generated_at: :desc, id: :desc).first
    @roadmap_generation = latest_generation unless latest_generation&.applied_at?
  end

  def set_project
    @project = current_user.projects.find(params[:project_id])
  end

  def plan_params
    params.require(:plan).permit(
      :project_title, :generation_id,
      milestones: [ :name, :change_kind, :operation, :target_milestone_id,
        items: [ :name, :source_references_json, :operation, :target_item_id, :target_milestone_id, :merge_target_name, :changes ] ]
    )
  end

  def load_requirements_documents
    @requirements_documents = @project.persisted_resource_attachments.select do |attachment|
      Project.supported_planning_source?(attachment)
    end
  end

  def selected_requirements_documents
    ids = Array(params[:requirements_document_ids].presence || params[:requirements_document_id]).reject(&:blank?).map(&:to_s).uniq
    return [] if ids.empty?

    attachments = @project.persisted_resource_attachments.where(id: ids).to_a
    unless attachments.size == ids.size && attachments.all? { |attachment| Project.supported_planning_source?(attachment) }
      raise ActiveRecord::RecordNotFound, "Choose one or more PDF, CSV, or image sources uploaded to this project."
    end

    ids.map { |id| attachments.find { |attachment| attachment.id.to_s == id } }
  end

  def normalize_plan(plan)
    plan[:milestones] = collection(plan[:milestones]).map do |milestone|
      milestone[:items] = collection(milestone[:items])
      milestone
    end
    plan
  end

  def collection(value)
    value.is_a?(Hash) ? value.values : Array(value)
  end

  def generation_to_apply(generation_id)
    return if generation_id.blank?

    @project.ai_generations.succeeded.find(generation_id)
  end
end
