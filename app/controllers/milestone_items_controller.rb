class MilestoneItemsController < ApplicationController
  before_action :authenticate_user!
  before_action :set_project_and_milestone
  before_action :set_item, only: [ :update, :destroy ]

  def create
    item = @milestone.milestone_items.new(item_params)
    item.position = @milestone.milestone_items.maximum(:position).to_i + 1
    if item.save
      @project.notify_subscribers
      redirect_to @project, notice: "Milestone item added."
    else
      redirect_to @project, alert: item.errors.full_messages.to_sentence
    end
  end

  def update
    if @item.update(item_params)
      @project.notify_subscribers
      redirect_to @project, notice: "Milestone item updated."
    else
      redirect_to @project, alert: @item.errors.full_messages.to_sentence
    end
  end

  def destroy
    @item.destroy!
    @project.notify_subscribers
    redirect_to @project, notice: "Milestone item deleted."
  end

  private

  def set_project_and_milestone
    @project = current_user.projects.find(params[:project_id])
    @milestone = @project.milestones.find(params[:milestone_id])
  end

  def set_item
    @item = @milestone.milestone_items.find(params[:id])
  end

  def item_params
    params.require(:milestone_item).permit(:name, :completed)
  end
end
