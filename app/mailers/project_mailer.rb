class ProjectMailer < ApplicationMailer
  def client_invitation
    @project = params[:project]
    mail(to: @project.client_email, subject: "#{@project.creator.display_name} shared #{@project.name} with you")
  end
end
