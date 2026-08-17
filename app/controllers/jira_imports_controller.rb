class JiraImportsController < ApplicationController
  before_action :authenticate_user!
  before_action :set_project

  def show
    load_jira_imports
  end

  def create
    if current_user.demo_account?
      redirect_to project_jira_import_path(@project), alert: "Uploads are disabled in the demo."
      return
    end

    upload = params[:jira_csv]
    if upload.blank?
      redirect_to project_jira_import_path(@project), alert: "Choose a Jira CSV to upload."
      return
    end

    unless upload.original_filename.to_s.downcase.end_with?(".csv")
      redirect_to project_jira_import_path(@project), alert: "Jira imports must be CSV files."
      return
    end

    @project.resources.attach(upload)
    if @project.save
      document = @project.resources.attachments.last
      Ai::ExtractDocumentText.new(document.blob).call
      @project.record_activity(current_user, "uploaded", "CSV", document.filename.to_s)
      if project_onboarding_state(@project)["active_action"] == "jira"
        update_project_onboarding_state(@project, step: "notion", active_action: nil, context_kind: "Jira import")
        redirect_to project_onboarding_path(@project), notice: "Jira CSV uploaded."
      else
        redirect_to project_jira_import_path(@project), notice: "Jira CSV uploaded and ready for milestone planning."
      end
    else
      load_jira_imports
      flash.now[:alert] = @project.errors[:resources].to_sentence
      render :show, status: :unprocessable_content
    end
  end

  private

  def set_project
    @project = current_user.projects.find(params[:project_id])
  end

  def load_jira_imports
    @jira_imports = @project.persisted_resource_attachments.select { |attachment| Project.csv_resource?(attachment) }
  end
end
