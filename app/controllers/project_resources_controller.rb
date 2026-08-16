class ProjectResourcesController < ApplicationController
  before_action :authenticate_user!
  before_action :set_project
  before_action :require_creator!, only: :destroy

  def show
    @resource = @project.persisted_resource_attachments.find(params[:id])
    @preview_kind = preview_kind
  rescue ActiveRecord::RecordNotFound
    head :not_found
  end

  def destroy
    resource = @project.persisted_resource_attachments.find(params[:id])
    resource.purge_later
    redirect_to friendly_project_path(@project.creator.username, @project.slug), notice: "Project resource deleted."
  end

  private

  def set_project
    @project = Project.find(params[:project_id])
    raise ActiveRecord::RecordNotFound unless @project.creator == current_user || @project.client_authorized?(current_user)
  end

  def require_creator!
    raise ActiveRecord::RecordNotFound unless @project.creator == current_user
  end

  def preview_kind
    return :image if @resource.image?
    return :video if Project::MATERIAL_VIDEO_TYPES.include?(@resource.content_type)
    return :pdf if @resource.content_type == "application/pdf"
    return :text if Project::GENERATED_REQUIREMENTS_TYPES.include?(@resource.content_type)
    return :csv if Project.supported_document?(@resource)

    :unavailable
  end
end
