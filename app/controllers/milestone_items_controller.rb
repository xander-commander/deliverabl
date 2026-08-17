class MilestoneItemsController < ApplicationController
  before_action :authenticate_user!
  before_action :set_project_and_milestone
  before_action :set_item, only: [ :update, :destroy, :move ]

  def create
    item = @milestone.milestone_items.new(item_params)
    item.position = @milestone.milestone_items.maximum(:position).to_i + 1
    if item.save
      @project.record_activity(current_user, "created", "item", item.name, trackable: item)
      redirect_to friendly_project_path(@project.creator.username, @project.slug), notice: "Milestone item added."
    else
      redirect_to friendly_project_path(@project.creator.username, @project.slug), alert: item.errors.full_messages.to_sentence
    end
  end

  def update
    was_complete = @project.complete?
    if @item.update(item_params)
      @project.record_activity(current_user, @item.completed? ? "completed" : "updated", "item", @item.name, trackable: @item)
      @project.source_application&.sync_completion!
      redirect_to project_location(celebrate: !was_complete && @project.reload.complete?), notice: "Milestone item updated."
    else
      redirect_to friendly_project_path(@project.creator.username, @project.slug), alert: @item.errors.full_messages.to_sentence
    end
  end

  def destroy
    @item.destroy!
    @project.record_activity(current_user, "removed", "item", @item.name)
    redirect_to friendly_project_path(@project.creator.username, @project.slug), notice: "Milestone item deleted."
  end

  def bulk_update
    completed = ActiveModel::Type::Boolean.new.cast(params[:completed])
    items = @milestone.milestone_items
    was_complete = @project.complete?
    items.update_all(completed: completed, updated_at: Time.current)
    @milestone.synchronize_status_from_items!
    @project.record_activity(current_user, completed ? "completed" : "reopened", "items", "#{items.count} items")
    @project.source_application&.sync_completion!
    redirect_to project_location(celebrate: !was_complete && @project.reload.complete?), notice: "All milestone items marked #{completed ? 'complete' : 'incomplete'}."
  end

  def move
    direction = params[:direction].to_s
    unless %w[up down].include?(direction)
      redirect_to project_location, alert: "Choose whether to move the milestone item up or down."
      return
    end

    moved = MilestoneItem.transaction do
      items = @milestone.milestone_items.lock.to_a
      current_index = items.index { |item| item.id == @item.id }
      target_index = current_index + (direction == "up" ? -1 : 1)
      next false unless target_index.between?(0, items.length - 1)

      items[current_index], items[target_index] = items[target_index], items[current_index]
      now = Time.current
      items.each_with_index do |item, index|
        item.update_columns(position: index + 1, updated_at: now) unless item.position == index + 1
      end
      @project.touch
      true
    end

    message = moved ? "Milestone item moved." : "Milestone item is already at the edge of the list."
    redirect_to project_location, notice: message
  end

  private

  def set_project_and_milestone
    @project = current_user.accessible_projects.find(params[:project_id])
    unless @project.creator == current_user || @project.collaborator?(current_user)
      redirect_to friendly_project_path(@project.creator.username, @project.slug), alert: "You have view-only access to this project."
      return
    end
    @milestone = @project.milestones.find(params[:milestone_id])
  end

  def set_item
    @item = @milestone.milestone_items.find(params[:id])
  end

  def item_params
    params.require(:milestone_item).permit(:name, :completed)
  end

  def project_location(celebrate: false)
    if params[:return_to] == "tracker"
      return client_project_path(@project.share_token, selected_milestone: @milestone.id)
    end

    friendly_project_path(@project.creator.username, @project.slug, celebrate: ("1" if celebrate), open_milestone: @milestone.id, anchor: "milestone-#{@milestone.id}")
  end
end
