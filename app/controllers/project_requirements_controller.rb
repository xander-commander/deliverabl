class ProjectRequirementsController < ApplicationController
  before_action :authenticate_user!
  before_action :set_project

  def new
    @answers = answers_from_params
  end

  def create
    @answers = answers_from_params
    result = Ai::GenerateRequirements.new(
      project: @project,
      user: current_user,
      answers: @answers,
      client: ai_client
    ).call
    assign_generation_result(result)
    @decisions.any? ? render(:decisions) : render(:review)
  rescue Ai::Error => error
    flash.now[:alert] = error.message
    render :new, status: :unprocessable_content
  end

  def change_answers
    @answers = answers_from_params
    render :new
  end

  def resolve
    @project.ai_generations.succeeded.find(params[:generation_id])
    result = Ai::FinalizeRequirements.new(
      project: @project,
      user: current_user,
      draft: parsed_json_param(:draft),
      decisions: parsed_json_param(:decisions),
      responses: decision_responses,
      client: ai_client
    ).call
    assign_generation_result(result)
    render :review
  rescue JSON::ParserError, ActiveRecord::RecordNotFound
    redirect_to new_project_project_requirements_path(@project), alert: "Generate the requirements again before resolving decisions."
  rescue Ai::Error => error
    flash.now[:alert] = error.message
    assign_decision_state
    render :decisions, status: :unprocessable_content
  end

  def skip_decisions
    @project.ai_generations.succeeded.find(params[:generation_id])
    @document = Ai::GenerateRequirements.render_document(parsed_json_param(:draft))
    @generation_id = params[:generation_id]
    @answers = answers_from_params
    render :review
  rescue JSON::ParserError, ActiveRecord::RecordNotFound
    redirect_to new_project_project_requirements_path(@project), alert: "Generate the requirements again before reviewing them."
  end

  def save
    document = params[:document].to_s.strip
    if document.blank?
      @answers = answers_from_params
      @document = document
      @generation_id = params[:generation_id]
      flash.now[:alert] = "Requirements cannot be blank."
      render :review, status: :unprocessable_content
      return
    end

    generation = @project.ai_generations.succeeded.find(params[:generation_id])
    attachment = attach_requirements({
      io: StringIO.new(document),
      filename: "#{@project.slug}-requirements.md",
      content_type: "text/markdown"
    })
    generation.update!(applied_at: Time.current)
    @project.record_activity(current_user, "created", "requirements", attachment.filename.to_s)
    initialize_github_readme
    resume_autonomous_build_if_waiting
    if project_onboarding_state(@project)["active_action"] == "requirements"
      update_project_onboarding_state(@project, step: "jira", active_action: nil, context_kind: "requirements")
      redirect_to project_onboarding_path(@project)
    else
      redirect_to saved_project_project_requirements_path(@project, resource_id: attachment.id)
    end
  rescue ActiveRecord::RecordNotFound
    redirect_to new_project_project_requirements_path(@project), alert: "Generate the requirements again before saving."
  end

  def saved
    @requirements = @project.persisted_resource_attachments.where(resource_type: "requirements").find(params[:resource_id])
  end

  def upload
    upload = params[:requirements_document]
    unless upload.present? && upload.content_type.in?([ Project::MATERIAL_PDF_TYPE, *Project::MATERIAL_CSV_TYPES ])
      redirect_to project_location, alert: "Choose a PDF or CSV requirements document to upload."
      return
    end

    attachment = attach_requirements(upload)
    Ai::ExtractDocumentText.new(attachment.blob).call
    @project.record_activity(current_user, "uploaded", "requirements", attachment.filename.to_s)
    redirect_to project_location, notice: "Requirements uploaded."
  rescue ActiveRecord::RecordInvalid
    redirect_to project_location, alert: @project.errors[:resources].to_sentence.presence || "Requirements could not be uploaded."
  end

  private

  def set_project
    @project = current_user.projects.find(params[:project_id])
  end

  def ai_client
    Rails.application.config.x.ai.client_factory.call
  end

  def answers_from_params
    source = params[:answers].respond_to?(:permit) ? params.require(:answers).permit(*Ai::GenerateRequirements::QUESTIONS.keys) : {}
    Ai::GenerateRequirements::QUESTIONS.keys.index_with { |key| source[key].to_s }
  end

  def assign_generation_result(result)
    @answers ||= answers_from_params
    @document = result.fetch(:document)
    @draft = result[:draft]
    @decisions = Array(result[:decisions])
    @generation_id = result.fetch(:generation_id)
  end

  def assign_decision_state
    @answers = answers_from_params
    @draft = parsed_json_param(:draft)
    @decisions = parsed_json_param(:decisions)
    @generation_id = params[:generation_id]
  rescue JSON::ParserError
    @draft = {}
    @decisions = []
  end

  def parsed_json_param(key)
    value = params[key].to_s
    raise JSON::ParserError, "Requirements draft is too large" if value.bytesize > 100_000

    JSON.parse(value)
  end

  def decision_responses
    selections = params[:decision_selection].respond_to?(:to_unsafe_h) ? params[:decision_selection].to_unsafe_h : {}
    custom = params[:decision_custom].respond_to?(:to_unsafe_h) ? params[:decision_custom].to_unsafe_h : {}
    return selections.to_h do |id, selection|
      response = case selection
      when "__custom__" then custom[id].to_s.strip.presence || "Decide later"
      when "__deferred__" then "Decide later"
      else selection.to_s
      end
      [ id, response ]
    end if selections.any?

    responses = params[:decision_responses].respond_to?(:to_unsafe_h) ? params[:decision_responses].to_unsafe_h : {}
    deferred = params[:decision_deferred].respond_to?(:to_unsafe_h) ? params[:decision_deferred].to_unsafe_h : {}
    responses.merge(deferred.transform_values { "Decide later" })
  end

  def attach_requirements(attachable)
    @project.resources.attach(attachable)
    @project.save!
    attachment = @project.resources.attachments.order(:created_at, :id).last
    attachment.update!(resource_type: "requirements")
    attachment
  end

  def resume_autonomous_build_if_waiting
    build = @project.autonomous_build
    if build.blank? && @project.autonomous?
      Autonomous::BuildOrchestrator.start!(@project)
    elsif build&.generating_requirements?
      Autonomous::RunPhaseJob.perform_later(build.id)
    end
  end

  def initialize_github_readme
    repository = @project.github_repository
    return unless repository&.created?

    Github::InitializeReadme.new(repository: repository).call
  rescue Github::Client::Error => error
    Rails.logger.info("GitHub README initialization failed project_id=#{@project.id} error=#{error.class.name}")
    flash[:alert] = "Requirements were saved, but Deliverabl could not initialize the repository README. Your repository is safe, and you can retry from Code."
  end

  def project_location
    friendly_project_path(@project.creator.username, @project.slug, anchor: "project-resources")
  end
end
