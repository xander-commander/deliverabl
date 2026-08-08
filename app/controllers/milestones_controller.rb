class MilestonesController < ApplicationController
  before_action :authenticate_user!
  before_action :set_project
  before_action :set_milestone, only: [ :update, :destroy ]

  def create
    @milestone = @project.milestones.new(milestone_params)
    @milestone.position = @project.milestones.maximum(:position).to_i + 1
    if @milestone.save
      @project.record_activity(current_user, "created", "milestone", @milestone.name)
      @project.notify_subscribers
      redirect_to @project, notice: "Milestone added."
    else
      redirect_to @project, alert: @milestone.errors.full_messages.to_sentence
    end
  end

  def update
    if @milestone.update(milestone_params)
      @project.record_activity(current_user, "updated", "milestone", @milestone.name)
      @project.notify_subscribers
      redirect_to @project, notice: "Milestone updated."
    else
      redirect_to @project, alert: @milestone.errors.full_messages.to_sentence
    end
  end

  def destroy
    @milestone.destroy!
    @project.record_activity(current_user, "removed", "milestone", @milestone.name)
    @project.notify_subscribers
    redirect_to @project, notice: "Milestone deleted."
  end

  private

  def set_project
    @project = current_user.accessible_projects.find(params[:project_id])
    unless @project.creator == current_user || @project.collaborator?(current_user)
      redirect_to project_path(@project), alert: "You have view-only access to this project."
      return
    end
  end

  def set_milestone
    @milestone = @project.milestones.find(params[:id])
  end

  def milestone_params
    params.require(:milestone).permit(:name, :goal, :outcome, :status, :due_date, screenshots: [])
  end
end
