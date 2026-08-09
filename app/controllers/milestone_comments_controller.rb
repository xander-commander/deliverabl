class MilestoneCommentsController < ApplicationController
  before_action :authenticate_user!
  before_action :set_project_and_milestone
  before_action :require_commenting_access, only: [ :create, :update ]
  before_action :set_comment, only: [ :update, :destroy ]

  def create
    comment = @milestone.milestone_comments.new(comment_params.merge(user: current_user))

    if comment.save
      @project.record_activity(current_user, "created", "comment", @milestone.name)
      notify_other_party(comment)
      redirect_to_project notice: "Comment posted."
    else
      redirect_to_project alert: comment.errors.full_messages.to_sentence
    end
  end

  def update
    unless @comment.user == current_user
      redirect_to_project alert: "You can only edit your own comments."
      return
    end

    if @comment.update(comment_params)
      @project.record_activity(current_user, "updated", "comment", @milestone.name)
      redirect_to_project notice: "Comment updated."
    else
      redirect_to_project alert: @comment.errors.full_messages.to_sentence
    end
  end

  def destroy
    unless @comment.user == current_user || @project.creator == current_user
      redirect_to_project alert: "You cannot delete this comment."
      return
    end

    @comment.destroy!
    @project.record_activity(current_user, "removed", "comment", @milestone.name)
    redirect_to_project notice: "Comment deleted."
  end

  private

  def set_project_and_milestone
    @project = Project.find(params[:project_id])
    unless @project.client_authorized?(current_user)
      redirect_to dashboard_path, alert: "You do not have access to this project."
      return
    end

    @milestone = @project.milestones.find(params[:milestone_id])
  end

  def set_comment
    @comment = @milestone.milestone_comments.find(params[:id])
  end

  def require_commenting_access
    return if @project.can_comment?(current_user)

    redirect_to_project alert: "Commenting is not enabled for this project."
  end

  def comment_params
    params.require(:milestone_comment).permit(:body)
  end

  def notify_other_party(comment)
    recipient = current_user == @project.creator ? @project.client_email : @project.creator.email
    return if recipient.blank?

    ProjectMailer.with(project: @project, comment: comment, email: recipient).milestone_comment_added.deliver_later
  end

  def redirect_to_project(**flash)
    anchor = "milestone-comments-#{@milestone.id}"
    destination = if current_user == @project.creator
      project_path(@project, anchor: anchor)
    else
      client_project_path(@project.share_token, anchor: anchor)
    end
    redirect_to destination, **flash
  end
end
