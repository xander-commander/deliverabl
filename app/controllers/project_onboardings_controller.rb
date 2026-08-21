class ProjectOnboardingsController < ApplicationController
  STEPS = %w[requirements jira notion upload notes milestones].freeze

  before_action :authenticate_user!
  before_action :set_project

  def show
    state = project_onboarding_state(@project)
    @step = requested_step || state["step"].presence_in(STEPS) || "requirements"
    update_project_onboarding_state(@project, step: @step, active_action: nil)
    load_milestone_context if @step == "milestones"
  end

  def requirements
    update_project_onboarding_state(@project, step: "requirements", active_action: "requirements")
    redirect_to new_project_project_requirements_path(@project)
  end

  def jira
    update_project_onboarding_state(@project, step: "jira", active_action: "jira")
    redirect_to project_jira_import_path(@project)
  end

  def notion
    update_project_onboarding_state(@project, step: "notion", active_action: "notion")
    redirect_to project_notion_import_path(@project)
  end

  def upload
    uploads = Array(params.dig(:project, :resources)).compact_blank
    if uploads.empty?
      redirect_to project_onboarding_path(@project, step: "upload"), alert: "Choose at least one project resource to upload."
      return
    end

    previous_ids = @project.persisted_resource_attachments.ids
    @project.resources.attach(uploads)
    unless @project.save
      @project.persisted_resource_attachments.where.not(id: previous_ids).each(&:purge)
      redirect_to project_onboarding_path(@project, step: "upload"), alert: @project.errors[:resources].to_sentence
      return
    end

    attachments = @project.persisted_resource_attachments.where.not(id: previous_ids).to_a
    attachments.each do |attachment|
      Ai::ExtractDocumentText.new(attachment.blob).call if Project.supported_document?(attachment)
      @project.record_activity(current_user, "uploaded", attachment.filename.extension_without_delimiter.to_s.upcase, attachment.filename.to_s)
    end
    update_project_onboarding_state(
      @project,
      step: "notes",
      active_action: nil,
      context_kind: "uploaded resources"
    )
    redirect_to project_onboarding_path(@project), notice: "Project resources uploaded."
  rescue Ai::Error => error
    redirect_to project_onboarding_path(@project, step: "upload"), alert: error.message
  end

  def note
    project_note = @project.project_notes.new(note_params.merge(user: current_user))
    if project_note.save
      @project.record_activity(current_user, "created", "note")
      update_project_onboarding_state(@project, step: "milestones", active_action: nil, context_kind: "project note")
      redirect_to project_onboarding_path(@project), notice: "Project note saved."
    else
      redirect_to project_onboarding_path(@project, step: "notes"), alert: project_note.errors.full_messages.to_sentence
    end
  end

  def generate_milestones
    save_comparable_products
    load_milestone_context
    Ai::StartProjectPlanGeneration.new(
      project: @project,
      user: current_user,
      requirements: original_project_context,
      documents: @context_documents,
      notes: @context_notes
    ).call
    clear_project_onboarding_state(@project)
    redirect_to project_location, notice: "Deliverabl is building your roadmap. You can keep working and return when it’s ready."
  rescue Ai::Error => error
    @step = "milestones"
    flash.now[:alert] = error.message
    render :show, status: :unprocessable_content
  end

  def finish
    clear_project_onboarding_state(@project)
    redirect_to project_location
  end

  private

  def set_project
    @project = current_user.projects.find(params[:project_id])
  end

  def requested_step
    params[:step].presence_in(STEPS)
  end

  def note_params
    params.require(:project_note).permit(:body)
  end

  def save_comparable_products
    products = params[:comparable_products_text].to_s.split(",").filter_map { |value| value.strip.presence }.first(5)
    @project.update!(comparable_products: products) if products != @project.comparable_products
  end

  def load_milestone_context
    @context_documents = @project.persisted_resource_attachments.select { |attachment| Project.supported_planning_source?(attachment) }
    @context_notes = @project.project_notes.to_a
  end

  def original_project_context
    details = [
      "Project name: #{@project.name}",
      ("Project description: #{@project.description}" if @project.description.present?),
      "Project type: #{@project.project_kind_label}"
    ].compact
    details.join("\n")
  end

  def project_location
    friendly_project_path(@project.creator.username, @project.slug)
  end
end
