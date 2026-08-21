class ProjectMailer < ApplicationMailer
  def client_invitation
    @project = params[:project]
    @invited_email = params[:email] || @project.client_email
    mail(to: @invited_email, subject: "#{@project.creator.display_name} shared #{@project.name} with you")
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

  def application_received
    @application = params[:application]
    @project = @application.opportunity
    mail(to: @project.creator.email, subject: "#{@application.user.display_name} joined #{@project.name}")
  end

  def application_completed
    @application = params[:application]
    @project = @application.opportunity
    mail(to: @project.creator.email, subject: "#{@application.user.display_name} completed #{@project.name}")
  end

  def autonomous_build_ready
    @project = params[:project]
    mail(to: @project.creator.email, subject: "#{@project.name} is ready")
  end
end
