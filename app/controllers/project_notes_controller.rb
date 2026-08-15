class ProjectNotesController < ApplicationController
  before_action :authenticate_user!
  before_action :set_project
  before_action :set_note, only: :destroy

  def create
    note = @project.project_notes.new(note_params.merge(user: current_user))
    if note.save
      @project.record_activity(current_user, "created", "note")
      redirect_to project_location(open_notes: true), notice: "Note saved."
    else
      redirect_to project_location(open_notes: true), alert: note.errors.full_messages.to_sentence
    end
  end

  def destroy
    unless @note.user == current_user || @project.creator == current_user
      redirect_to project_location, alert: "You cannot delete this note."
      return
    end

    @note.destroy!
    @project.record_activity(current_user, "removed", "note")
    redirect_to project_location(open_notes: true), notice: "Note deleted."
  end

  private

  def set_project
    @project = current_user.accessible_projects.find(params[:project_id])
    return if @project.creator == current_user || @project.collaborator?(current_user)

    redirect_to friendly_project_path(@project.creator.username, @project.slug), alert: "You have view-only access to this project."
  end

  def set_note
    @note = @project.project_notes.find(params[:id])
  end

  def note_params
    params.require(:project_note).permit(:body)
  end

  def project_location(open_notes: false)
    friendly_project_path(@project.creator.username, @project.slug, open_notes: open_notes ? 1 : nil)
  end
end
