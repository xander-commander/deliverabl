class NotionImportsController < ApplicationController
  before_action :authenticate_user!
  before_action :set_project

  def show
    load_notion_imports
  end

  def create
    if current_user.demo_account?
      redirect_to project_notion_import_path(@project), alert: "Uploads are disabled in the demo."
      return
    end

    upload = params[:notion_export]
    if upload.blank?
      redirect_to project_notion_import_path(@project), alert: "Choose a Notion PDF or CSV to upload."
      return
    end

    unless notion_export?(upload)
      redirect_to project_notion_import_path(@project), alert: "Notion imports must be PDF or CSV files."
      return
    end

    previous_ids = @project.persisted_resource_attachments.ids
    @project.resources.attach(upload)
    unless @project.save
      @project.persisted_resource_attachments.where.not(id: previous_ids).each(&:purge)
      load_notion_imports
      flash.now[:alert] = @project.errors[:resources].to_sentence
      render :show, status: :unprocessable_content
      return
    end

    document = @project.persisted_resource_attachments.where.not(id: previous_ids).last
    document.update!(resource_type: "notion_import")
    document.blob.update!(metadata: document.blob.metadata.merge("import_source" => "notion"))
    Ai::ExtractDocumentText.new(document.blob).call
    @project.record_activity(current_user, "uploaded", document.filename.extension_without_delimiter.to_s.upcase, document.filename.to_s)

    if project_onboarding_state(@project)["active_action"] == "notion"
      update_project_onboarding_state(@project, step: "upload", active_action: nil, context_kind: "Notion import")
      redirect_to project_onboarding_path(@project), notice: "Notion export uploaded."
    else
      redirect_to project_notion_import_path(@project), notice: "Notion export uploaded and ready as project context."
    end
  rescue Ai::Error => error
    redirect_to project_notion_import_path(@project), alert: error.message
  end

  private

  def set_project
    @project = current_user.projects.find(params[:project_id])
  end

  def load_notion_imports
    @notion_imports = @project.persisted_resource_attachments.where(resource_type: "notion_import")
  end

  def notion_export?(upload)
    extension = File.extname(upload.original_filename.to_s).downcase
    extension.in?(%w[.pdf .csv])
  end
end
