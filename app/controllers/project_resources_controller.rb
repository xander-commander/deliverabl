class ProjectResourcesController < ApplicationController
  before_action :authenticate_user!
  before_action :set_project
  before_action :set_resource
  before_action :require_creator!, only: [ :update, :destroy ]

  def show
    @preview_kind = preview_kind
    @document = utf8_document if @preview_kind == :text
  rescue ActiveRecord::RecordNotFound
    head :not_found
  end

  def update
    raise ActiveRecord::RecordNotFound unless editable_requirements?

    @document = params[:content].to_s
    if @document.strip.blank?
      render_edit_error("Requirements cannot be blank.")
      return
    end
    if @document.bytesize > Project::MATERIAL_MAX_SIZE
      render_edit_error("Requirements must be 10 MB or smaller.")
      return
    end

    replace_resource_contents(@document)
    @project.record_activity(current_user, "updated", "requirements", @resource.filename.to_s)
    redirect_to project_project_resource_path(@project, @resource), notice: "Requirements saved."
  end

  def destroy
    @resource.purge_later
    redirect_to friendly_project_path(@project.creator.username, @project.slug), notice: "Project resource deleted."
  end

  private

  def set_project
    @project = Project.find(params[:project_id])
    raise ActiveRecord::RecordNotFound unless @project.creator == current_user || @project.client_authorized?(current_user)
  end

  def set_resource
    @resource = @project.persisted_resource_attachments.find(params[:id])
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

  def editable_requirements?
    Project.requirements_resource?(@resource) && Project::GENERATED_REQUIREMENTS_TYPES.include?(@resource.content_type)
  end

  def render_edit_error(message)
    @preview_kind = preview_kind
    flash.now[:alert] = message
    render :show, status: :unprocessable_content
  end

  def utf8_document
    @resource.download.dup.force_encoding(Encoding::UTF_8).scrub
  end

  def replace_resource_contents(document)
    previous_blob = @resource.blob
    replacement_blob = ActiveStorage::Blob.create_and_upload!(
      io: StringIO.new(document),
      filename: @resource.filename,
      content_type: @resource.content_type
    )
    @resource.update!(blob: replacement_blob)
    previous_blob.purge_later if previous_blob.attachments.none?
  rescue StandardError
    replacement_blob&.purge_later if replacement_blob&.attachments&.none?
    raise
  end
end
