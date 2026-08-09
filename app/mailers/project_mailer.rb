class ProjectMailer < ApplicationMailer
  def client_invitation
    @project = params[:project]
    @invited_email = params[:email] || @project.client_email
    mail(to: @invited_email, subject: "#{@project.creator.display_name} shared #{@project.name} with you")
  end

  def project_updated
    @project = params[:project]
    mail(to: params[:email], subject: "New update for #{@project.name}")
  end

  def daily_activity_recap
    @project = params[:project]
    @activities = params[:activities]
    mail(to: params[:email], subject: "Daily activity recap for #{@project.name}")
  end

  def milestone_comment_added
    @project = params[:project]
    @comment = params[:comment]
    mail(to: params[:email], subject: "New comment on #{@comment.milestone.name}")
  end
end
