class MilestoneItemsController < ApplicationController
  before_action :authenticate_user!
  before_action :set_project_and_milestone
  before_action :set_item, only: [ :update, :destroy ]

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

  def reorder
    requested_ids = Array(params[:item_ids]).map { |id| Integer(id.to_s, 10) }
    reordered = MilestoneItem.transaction do
      items = @milestone.milestone_items.lock.to_a
      existing_ids = items.map(&:id)
      next false unless requested_ids.uniq.length == requested_ids.length && requested_ids.sort == existing_ids.sort

      items_by_id = items.index_by(&:id)
      now = Time.current
      requested_ids.each_with_index do |id, index|
        item = items_by_id.fetch(id)
        item.update_columns(position: index + 1, updated_at: now) unless item.position == index + 1
      end
      @project.touch
      true
    end

    head(reordered ? :no_content : :unprocessable_content)
  rescue ArgumentError
    head :unprocessable_content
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
