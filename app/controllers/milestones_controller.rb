class MilestonesController < ApplicationController
  before_action :authenticate_user!
  before_action :set_project
  before_action :require_creator!, only: :destroy_all
  before_action :set_milestone, only: [ :update, :destroy, :move, :rollback ]

  def create
    @milestone = @project.milestones.new(milestone_params)
    @milestone.position = @project.milestones.maximum(:position).to_i + 1
    if @milestone.save
      @project.record_activity(current_user, "created", "milestone", @milestone.name, trackable: @milestone)
      redirect_to friendly_project_path(@project.creator.username, @project.slug), notice: "Milestone added."
    else
      redirect_to friendly_project_path(@project.creator.username, @project.slug), alert: @milestone.errors.full_messages.to_sentence
    end
  end

  def update
    was_complete = @project.complete?
    was_current = @milestone.current?
    updated = Milestone.transaction do
      saved = @milestone.update(milestone_params)
      promote_next_milestone! if saved && was_current && @milestone.completed?
      saved
    end
    if updated
      action = @milestone.completed? ? "completed" : "updated"
      @project.record_activity(current_user, action, "milestone", @milestone.name, trackable: @milestone)
      @project.source_application&.sync_completion!
      @project.record_activity(current_user, "completed", "project", @project.name) if !was_complete && @project.reload.complete?
      redirect_to project_location(celebrate: !was_complete && @project.reload.complete?), notice: "Milestone updated."
    else
      redirect_to friendly_project_path(@project.creator.username, @project.slug), alert: @milestone.errors.full_messages.to_sentence
    end
  end

  def destroy
    was_complete = @project.complete?
    @milestone.destroy!
    @project.record_activity(current_user, "removed", "milestone", @milestone.name)
    @project.source_application&.sync_completion!
    redirect_to project_location(celebrate: !was_complete && @project.reload.complete?), notice: "Milestone deleted."
  end

  def destroy_all
    unless params[:delete_confirmation] == "DELETE"
      redirect_to edit_project_path(@project), alert: "Type DELETE in uppercase to confirm milestone deletion."
      return
    end

    milestone_count = @project.milestones.count
    Milestone.transaction do
      @project.milestones.destroy_all
      @project.record_activity(current_user, "removed", "milestones", milestone_count.to_s)
    end
    @project.source_application&.sync_completion!

    redirect_to edit_project_path(@project), notice: "All milestones deleted."
  end

  def move
    direction = params[:direction].to_s
    unless %w[up down].include?(direction)
      redirect_to project_location, alert: "Choose whether to move the milestone up or down."
      return
    end

    moved = Milestone.transaction do
      milestones = @project.milestones.lock.to_a
      current_index = milestones.index { |milestone| milestone.id == @milestone.id }
      target_index = current_index + (direction == "up" ? -1 : 1)
      next false unless target_index.between?(0, milestones.length - 1)

      milestones[current_index], milestones[target_index] = milestones[target_index], milestones[current_index]
      now = Time.current
      milestones.each_with_index do |milestone, index|
        milestone.update_columns(position: index + 1, updated_at: now) unless milestone.position == index + 1
      end
      @project.touch
      true
    end

    message = moved ? "Milestone moved." : "Milestone is already at the edge of the plan."
    redirect_to project_location, notice: message
  end

  def rollback
    Autonomous::RollbackMilestone.new(milestone: @milestone).call
    @project.record_activity(current_user, "rolled back to", "milestone", @milestone.name, trackable: @milestone)
    redirect_to project_location, notice: "Rolled back to how the app looked after \"#{@milestone.name}.\" This isn't a refund — it just restores that earlier version."
  rescue Autonomous::RollbackMilestone::NoShippedStateError => error
    redirect_to project_location, alert: error.message
  rescue Autonomous::Deploy::NoConnectedAccountError
    redirect_to project_location, alert: "Reconnect Railway before rolling back — we couldn't redeploy the earlier version."
  rescue Github::Client::Error, Hosting::Error => error
    redirect_to project_location, alert: "Rollback failed: #{error.message}"
  end

  private

  def set_project
    @project = current_user.accessible_projects.find(params[:project_id])
    unless @project.creator == current_user || @project.collaborator?(current_user)
      redirect_to friendly_project_path(@project.creator.username, @project.slug), alert: "You have view-only access to this project."
    end
  end

  def set_milestone
    @milestone = @project.milestones.find(params[:id])
  end

  def require_creator!
    return if @project.creator == current_user

    redirect_to friendly_project_path(@project.creator.username, @project.slug), alert: "Only the project creator can delete all milestones."
  end

  def milestone_params
    permitted = params.require(:milestone).permit(:name, :status, :due_date, :video_url, screenshots: [])
    permitted.delete(:video_url) if action_name == "create"
    permitted
  end

  def promote_next_milestone!
    upcoming = @project.milestones.upcoming
    next_milestone = upcoming.where("position > ?", @milestone.position).first || upcoming.first
    next_milestone&.update!(status: :current)
  end

  def project_location(celebrate: false)
    keep_open = @milestone&.persisted?
    friendly_project_path(@project.creator.username, @project.slug, celebrate: ("1" if celebrate), open_milestone: (@milestone.id if keep_open), anchor: ("milestone-#{@milestone.id}" if keep_open))
  end
end
