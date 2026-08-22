class ProjectsController < ApplicationController
  before_action :authenticate_user!
  before_action :require_github_connection!, only: [ :new, :create ]
  before_action :set_project, only: [ :show, :edit, :update, :destroy, :tracker, :tracker_frame ]
  before_action :load_project_workspace, only: :show

  def show
    load_used_milestone_sources
    load_roadmap_generation
    load_milestone_implementation_prompts
  end

  def tracker
  end

  # A distinct endpoint for the tracker's polling turbo-frame — Turbo refuses to
  # load a frame whose src matches the current page's own URL, so the frame on
  # the #tracker page can't just point back at itself.
  def tracker_frame
    render partial: "tracker_frame"
  end

  def friendly
    creator = User.find_by!("lower(username) = ?", params[:username].to_s.downcase)
    scope = current_user.admin? ? current_user.projects : current_user.accessible_projects
    @project = project_workspace_scope(scope).find_by!(creator: creator, slug: params[:project_slug])
    return redirect_to dashboard_path, alert: "You don't have access to this project." unless current_user.admin? || @project.creator == current_user

    load_used_milestone_sources
    load_roadmap_generation
    load_milestone_implementation_prompts
    render :show
  end

  def new
    @project = current_user.projects.new
    @ai_mode = params[:mode] == "generated"
  end

  def create
    @project = current_user.projects.new(project_params)
    if @project.save
      @project.record_activity(current_user, "created", "project", @project.name)
      update_project_onboarding_state(@project, step: "requirements")
      redirect_to project_onboarding_path(@project), notice: "Project created successfully. Optional setup can help Deliverabl understand it."
    else
      render :new, status: :unprocessable_content
    end
  end

  def edit
  end

  def update
    attributes = project_params
    resources = attributes.delete(:resources)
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

  def load_used_milestone_sources
    source_ids = @project.ai_generations
      .succeeded
      .where.not(applied_at: nil)
      .where(feature: %i[project_plan milestone_proposal])
      .pluck(:source_note_ids, :source_document_ids)
    @used_milestone_note_ids = source_ids.flat_map(&:first).map(&:to_i).uniq
    @used_milestone_document_ids = source_ids.flat_map(&:second).map(&:to_i).uniq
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

  def project_workspace_scope(scope, include_notes: true)
    workspace = scope.with_attached_resources.includes(:creator, { github_repository: :github_installation }, { project_activities: :user }, milestones: [ :milestone_items, { screenshots_attachments: :blob } ])
    include_notes ? workspace.includes(project_notes: :user) : workspace
  end

  def project_params
    params.require(:project).permit(
      :name, :client_name, :role_type, :other_role,
      :deadline, :resource_url, :show_on_portfolio,
      :demo_url, :description, :featured_on_hire, resources: []
    )
      .tap { |permitted| permitted.delete(:featured_on_hire) unless current_user.admin? }
  end

  def updated_project_area(attributes, resources)
    return "project resources" if resources.present?
    return "project link" if attributes.key?("resource_url")
    return "project settings" if (attributes.keys & %w[client_name role_type deadline]).any?

    "project details"
  end
end
