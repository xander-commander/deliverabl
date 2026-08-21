class ChangeRequestsController < ApplicationController
  before_action :authenticate_user!
  before_action :set_project

  def create
    change_request = @project.change_requests.new(change_request_params.merge(user: current_user))
    if change_request.save
      change_request.project_notes = @project.project_notes.where(id: Array(params.dig(:change_request, :note_ids)))
      @project.record_activity(current_user, "submitted", "change request", change_request.kind.humanize)
      redirect_to project_path(@project), notice: "Request submitted. Deliverabl will review it and structure the work."
    else
      redirect_to project_path(@project), alert: change_request.errors.full_messages.to_sentence
    end
  end

  private

  def set_project
    @project = current_user.projects.find(params[:project_id])
  end

  def change_request_params
    params.require(:change_request).permit(:kind, :description, :desired_outcome, :preserve_notes, :inspiration_reference, resources: [])
  end
end
