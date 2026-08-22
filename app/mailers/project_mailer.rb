class ProjectMailer < ApplicationMailer
  def autonomous_build_ready
    @project = params[:project]
    mail(to: @project.creator.email, subject: "#{@project.name} is ready")
  end
end
