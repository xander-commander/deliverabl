class ProjectsController < ApplicationController
  LAUNCH_PROJECT_KINDS = %w[personal_project coop_project client_project take_home_project].freeze
  before_action :authenticate_user!, except: [ :client_view, :client_signup ]
  before_action :require_github_connection!, only: [ :new, :create ]
  before_action :set_project, only: [ :show, :edit, :update, :destroy, :send_to_client ]
  before_action :load_project_workspace, only: :show
  before_action :set_shared_project, only: :client_view
  before_action :set_shared_project_for_signup, only: :client_signup

  def show
    sync_signalnest_demo_content
    load_used_milestone_sources
    load_roadmap_generation
    load_milestone_implementation_prompts
  end

  def friendly
    creator = User.find_by!("lower(username) = ?", params[:username].to_s.downcase)
    scope = current_user.admin? ? current_user.projects : current_user.accessible_projects
    @project = project_workspace_scope(scope).find_by!(creator: creator, slug: params[:project_slug])
    sync_signalnest_demo_content
    load_used_milestone_sources
    load_roadmap_generation
    load_milestone_implementation_prompts
    render :show
  end

  def new
    requested_kind = params[:project_kind].presence
    @project = current_user.projects.new(project_kind: requested_kind) if LAUNCH_PROJECT_KINDS.include?(requested_kind)
    @project ||= current_user.projects.new
    @project_kind_selected = LAUNCH_PROJECT_KINDS.include?(requested_kind)
    @ai_mode = params[:mode] == "generated"
  end

  def create
    @project = current_user.projects.new(project_params)
    if @project.save
      @project.record_activity(current_user, "created", "project", @project.name)
      update_project_onboarding_state(@project, step: "requirements")
      redirect_to project_onboarding_path(@project), notice: "Project created successfully. Optional setup can help Deliverabl understand it."
    else
      @project_kind_selected = true
      render :new, status: :unprocessable_content
    end
  end

  def edit
  end

  def update
    attributes = project_params
    resources = attributes.delete(:resources)
    if current_user.demo_account? && resources.present?
      redirect_to friendly_project_path(@project.creator.username, @project.slug), alert: "Uploads are disabled in the demo."
      return
    end
    @project.assign_attributes(attributes)
    @project.resources.attach(resources) if resources.present?
    updated = @project.save

    if updated
      @project.record_activity(current_user, "updated", updated_project_area(attributes, resources), @project.name)
      redirect_to friendly_project_path(@project.creator.username, @project.slug), notice: "Project updated successfully."
    else
      reload_project_workspace_with_resource_errors if resources.present?
      render resources.present? ? :show : :edit, status: :unprocessable_content
    end
  end

  def destroy
    unless params[:delete_confirmation] == "DELETE"
      if current_user.admin? && @project.creator != current_user
        redirect_to admin_root_path, alert: "Type DELETE in uppercase to confirm project deletion."
        return
      end
      flash.now[:alert] = "Type DELETE in uppercase to confirm project deletion."
      render :edit, status: :unprocessable_content
      return
    end

    @project.destroy!
    redirect_to(current_user.admin? ? admin_root_path : dashboard_path, notice: "Project deleted.")
  end

  def send_to_client
    if current_user.demo_account?
      redirect_to friendly_project_path(@project.creator.username, @project.slug), alert: "Invitations are disabled in the demo."
      return
    end
    unless @project.client_project? || @project.coop_project?
      redirect_to friendly_project_path(@project.creator.username, @project.slug), alert: "Change this personal project to client or co-op before inviting someone."
      return
    end

    email = params[:client_email].to_s.strip.downcase
    unless email.match?(URI::MailTo::EMAIL_REGEXP)
      redirect_to friendly_project_path(@project.creator.username, @project.slug), alert: "Enter a valid client email address."
      return
    end

    email_changed = @project.client_email.blank? || !@project.client_email.casecmp?(email)
    @project.update!(
      client_email: email,
      last_shared_at: Time.current,
      client_last_viewed_at: email_changed ? nil : @project.client_last_viewed_at
    )
    @project.project_memberships.find_or_create_by!(email: email) { |membership| membership.role = @project.view_and_comment? ? :commenter : :viewer }
    @project.record_activity(current_user, "invited", @project.view_and_comment? ? "commenter" : "viewer", email)
    ProjectMailer.with(project: @project).client_invitation.deliver_later
    redirect_to friendly_project_path(@project.creator.username, @project.slug), notice: "Private project invitation sent to #{email}."
  end

  def client_view
    if @project.opportunity?
      @existing_application = @project.project_applications.includes(:participant_project).find_by(user: current_user) if user_signed_in?
      render :opportunity
    elsif @project.personal_project? && current_user != @project.creator
      session[:user_return_to] = request.fullpath unless user_signed_in?
      redirect_to(user_signed_in? ? dashboard_path : new_user_session_path, alert: "This personal project is private to its creator.")
    elsif !@project.client_authorized?(current_user)
      session[:user_return_to] = request.fullpath
      render :private_access, status: :unauthorized
    else
      if current_user != @project.creator && (@project.client_last_viewed_at.nil? || @project.client_last_viewed_at < 15.minutes.ago)
        @project.update_column(:client_last_viewed_at, Time.current)
        @project.record_activity(current_user, "viewed", "project", @project.name)
      end
      render :client_view
    end
  end

  def client_signup
    unless (@project.client_project? || @project.coop_project?) && (@project.client_email.present? || @project.project_memberships.exists?)
      redirect_to client_project_path(@project.share_token), alert: "This project is not available for client access."
      return
    end

    requested_email = params.dig(:user, :email).to_s.strip.downcase
    unless @project.client_email&.casecmp?(requested_email) || @project.project_memberships.where(email: requested_email).exists?
      flash.now[:alert] = "Use the email address that received the invitation."
      render :private_access, status: :unprocessable_content
      return
    end

    existing_user = User.find_by("lower(email) = ?", requested_email)
    if existing_user
      redirect_to new_user_session_path, notice: "You already have an account. Sign in to view this project."
      return
    end

    @client = User.new(
      full_name: params.dig(:user, :full_name),
      username: params.dig(:user, :username),
      time_zone: params.dig(:user, :time_zone),
      email: requested_email,
      password: params.dig(:user, :password),
      password_confirmation: params.dig(:user, :password_confirmation),
      terms_accepted: "1"
    )

    if @client.save
      @project.project_memberships.where(email: requested_email).update_all(user_id: @client.id)
      sign_in(@client)
      redirect_to client_project_path(@project.share_token), notice: "Account created successfully."
    else
      render :private_access, status: :unprocessable_content
    end
  end

  private

  def load_roadmap_generation
    @project.ai_generations.pending.project_plan.find_each(&:mark_stale_failed!)
    latest_generation = @project.ai_generations.project_plan.order(generated_at: :desc, id: :desc).first
    @roadmap_generation = latest_generation unless latest_generation&.applied_at?
  end

  def load_milestone_implementation_prompts
    @milestone_implementation_prompts = {}
    @project.ai_generations.succeeded.milestone_implementation_prompt.order(generated_at: :desc).each do |generation|
      milestone_id = generation.request_payload["milestone_id"].to_i
      @milestone_implementation_prompts[milestone_id] ||= generation if milestone_id.positive?
    end
  end

  def sync_signalnest_demo_content
    return unless current_user.demo_account? && @project.creator == current_user && [ "Launch my SaaS", "SignalNest" ].include?(@project.name)

    if @project.name == "Launch my SaaS"
      @project.update_column(:name, "SignalNest")
      @project.project_activities.where(action: "created", subject: "project", detail: "Launch my SaaS").update_all(detail: "SignalNest", updated_at: Time.current)
    end

    updated_notes = @project.project_notes.where(body: DemosController::DEFAULT_NOTE).update_all(body: DemosController::SIGNALNEST_NOTE, updated_at: Time.current)
    @project.project_notes.reload if updated_notes.positive?
    @project.resources.attachments.select { |resource| resource.filename.to_s == "project-preview.png" }.each(&:purge)
    @project.resources.attachments.select { |resource| resource.filename.to_s.in?([ "signalnest_jira_import.csv", "Jira-export.csv" ]) }.each(&:purge)
    @project.resources.attachments.select { |resource| resource.filename.to_s == "saas_app_requirements_test.pdf" }.each(&:purge)
    requirements = @project.resources.attachments.find { |resource| resource.filename.to_s == DemosController::SIGNALNEST_REQUIREMENTS_FILENAME }
    unless requirements
      File.open(Rails.root.join("db/demo", DemosController::SIGNALNEST_REQUIREMENTS_FILENAME), "rb") do |file|
        @project.resources.attach(io: file, filename: DemosController::SIGNALNEST_REQUIREMENTS_FILENAME, content_type: "text/markdown")
      end
      requirements = @project.resources.attachments.find { |resource| resource.filename.to_s == DemosController::SIGNALNEST_REQUIREMENTS_FILENAME }
    end
    requirements.update!(resource_type: "requirements") unless Project.requirements_resource?(requirements)
    unless @project.resources.attachments.any? { |resource| resource.filename.to_s == "signalnest-dashboard.png" }
      File.open(Rails.root.join("db/demo/signalnest-dashboard.png"), "rb") do |file|
        @project.resources.attach(io: file, filename: "signalnest-dashboard.png", content_type: "image/png")
      end
    end
    sync_signalnest_demo_activities
  end

  def load_used_milestone_sources
    source_ids = @project.ai_generations
      .succeeded
      .where.not(applied_at: nil)
      .where(feature: %i[project_plan milestone_proposal])
      .pluck(:source_note_ids, :source_document_ids)
    @used_milestone_note_ids = source_ids.flat_map(&:first).map(&:to_i).uniq
    @used_milestone_document_ids = source_ids.flat_map(&:second).map(&:to_i).uniq
  end

  def sync_signalnest_demo_activities
    created_at = @project.project_activities.find_by(action: "created", subject: "project")&.occurred_at || @project.created_at
    @project.project_activities.where(action: "uploaded", subject: "CSV", detail: [ "signalnest_jira_import.csv", "Jira-export.csv" ]).delete_all
    @project.project_activities.where(action: "uploaded", subject: "PDF", detail: "saas_app_requirements_test.pdf").delete_all
    events = [
      [ "uploaded", "requirements", DemosController::SIGNALNEST_REQUIREMENTS_FILENAME ],
      [ "created", "note", nil ]
    ]
    events.each_with_index do |(action, subject, detail), index|
      @project.project_activities.find_or_create_by!(action: action, subject: subject, detail: detail) do |activity|
        activity.user = current_user
        activity.occurred_at = created_at + index + 1.second
      end
    end
    @project.project_activities.reload
  end

  def set_project
    scope = current_user.admin? && action_name == "destroy" ? Project.all : current_user.projects
    @project = scope.find(params[:id])
  end

  def load_project_workspace
    @project = project_workspace_scope(current_user.admin? ? Project.all : current_user.projects).find(@project.id)
  end

  def reload_project_workspace_with_resource_errors
    resource_errors = @project.errors[:resources].dup
    load_project_workspace
    resource_errors.each { |message| @project.errors.add(:resources, message) }
  end

  def set_shared_project
    @project = project_workspace_scope(Project.all, include_notes: false).find_by!(share_token: params[:share_token])
  end

  def set_shared_project_for_signup
    @project = Project.includes(:creator, project_memberships: :user).find_by!(share_token: params[:share_token])
  end

  def project_workspace_scope(scope, include_notes: true)
    workspace = scope.with_attached_resources.includes(:creator, { github_repository: :github_installation }, { project_memberships: :user }, { project_activities: :user }, milestones: [ :milestone_items, { screenshots_attachments: :blob }, { milestone_comments: :user } ])
    include_notes ? workspace.includes(project_notes: :user) : workspace
  end

  def project_params
    params.require(:project).permit(
      :name, :client_name, :source_type, :gig_platform, :role_type, :other_role,
      :deadline, :project_kind, :client_access, :resource_url, :show_on_portfolio,
      :demo_url,
      :description, :company_name, :participant_limit, :enrollment_deadline, :project_details_mode,
      :opportunity_poster, :featured_on_hire, resources: []
    )
      .tap { |permitted| permitted.delete(:featured_on_hire) unless current_user.admin? }
  end

  def updated_project_area(attributes, resources)
    return "project resources" if resources.present?
    return "project link" if attributes.key?("resource_url")
    return "client access" if attributes.key?("client_access")
    return "project settings" if (attributes.keys & %w[project_kind client_name role_type deadline]).any?

    "project details"
  end
end
