class ProjectMailer < ApplicationMailer
  def client_invitation
    @project = params[:project]
    mail(to: @project.client_email, subject: "#{@project.creator.display_name} shared #{@project.name} with you")
  end

  def project_updated
    @project = params[:project]
    mail(to: params[:email], subject: "New update for #{@project.name}")
  end

  def milestone_comment_added
    @project = params[:project]
    @comment = params[:comment]
    mail(to: params[:email], subject: "New comment on #{@comment.milestone.name}")
  end
end
