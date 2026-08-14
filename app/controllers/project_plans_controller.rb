class ProjectPlansController < ApplicationController
  before_action :authenticate_user!
  before_action :set_project

  def new
    load_requirements_documents
  end

  def create
    document = selected_requirements_document
    @plan = Ai::GenerateProjectPlan.new(
      project: @project,
      user: current_user,
      requirements: params[:requirements],
      document: document,
      client: ai_client
    ).call
    render :review
  rescue Ai::Error, ActiveRecord::RecordNotFound => error
    load_requirements_documents
    flash.now[:alert] = error.message
    render :new, status: :unprocessable_content
  end

  def upload_document
    if current_user.demo_account?
      redirect_to new_project_project_plan_path(@project), alert: "Uploads are disabled in the demo."
      return
    end

    upload = params[:requirements_document]
    if upload.blank?
      redirect_to new_project_project_plan_path(@project), alert: "Choose a PDF to upload."
      return
    end

    @project.resources.attach(upload)
    if @project.save
      document = @project.resources.attachments.last
      Ai::ExtractDocumentText.new(document.blob).call if document&.blob&.content_type == Project::MATERIAL_PDF_TYPE
      redirect_to new_project_project_plan_path(@project), notice: "Requirements document uploaded."
    else
      redirect_to new_project_project_plan_path(@project), alert: @project.errors[:resources].to_sentence
    end
  end

  def apply
    @plan = normalize_plan(plan_params.to_h.deep_symbolize_keys)
    Ai::ApplyProjectPlan.new(project: @project, plan: @plan).call
    @project.record_activity(current_user, "applied", "AI project plan")
    redirect_to friendly_project_path(@project.creator.username, @project.slug), notice: "Project plan applied. You can keep editing it anytime."
  rescue Ai::Error, ActiveRecord::RecordInvalid => error
    flash.now[:alert] = error.message
    render :review, status: :unprocessable_content
  end

  private

  def ai_client
    Rails.application.config.x.ai.client_factory.call(feature: :project_plan)
  end

  def set_project
    @project = current_user.projects.find(params[:project_id])
  end

  def plan_params
    params.require(:plan).permit(:project_title, milestones: [ :name, items: [ :name ] ])
  end

  def load_requirements_documents
    @requirements_documents = @project.persisted_resource_attachments.select do |attachment|
      attachment.blob.content_type == Project::MATERIAL_PDF_TYPE
    end
  end

  def selected_requirements_document
    id = params[:requirements_document_id]
    return if id.blank?

    attachment = @project.persisted_resource_attachments.find_by(id: id)
    unless attachment&.blob&.content_type == Project::MATERIAL_PDF_TYPE
      raise ActiveRecord::RecordNotFound, "Choose a PDF uploaded to this project."
    end

    attachment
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
end
