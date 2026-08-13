class ProjectApplicationsController < ApplicationController
  before_action :authenticate_user!
  before_action :set_opportunity

  def create
    unless @opportunity.accepting_participants?
      redirect_to client_project_path(@opportunity.share_token), alert: "This opportunity is no longer accepting participants."
      return
    end

    existing = @opportunity.project_applications.find_by(user: current_user)
    if existing
      redirect_to friendly_project_path(current_user.username, existing.participant_project.slug), notice: "You already joined this opportunity."
      return
    end

    application = nil
    ProjectApplication.transaction do
      participant_project = @opportunity.clone_for_participant!(current_user)
      application = @opportunity.project_applications.create!(user: current_user, participant_project: participant_project, resume: application_params[:resume])
    end
    ProjectMailer.with(application: application).application_received.deliver_later
    @opportunity.creator.notifications.create!(
      project: @opportunity,
      title: "#{current_user.display_name} joined #{@opportunity.name}"
    )
    redirect_to friendly_project_path(current_user.username, application.participant_project.slug), notice: "You joined #{@opportunity.name}. Your project is ready."
  rescue ActiveRecord::RecordInvalid => error
    redirect_to client_project_path(@opportunity.share_token), alert: error.record.errors.full_messages.to_sentence
  end

  private

  def set_opportunity
    @opportunity = Project.find_by!(share_token: params[:share_token])
    raise ActiveRecord::RecordNotFound unless @opportunity.opportunity?
  end

  def application_params
    params.fetch(:project_application, {}).permit(:resume)
  end
end
