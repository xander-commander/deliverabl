class ProjectSubscriptionsController < ApplicationController
  before_action :authenticate_user!

  def create
    project = Project.find_by!(share_token: params[:share_token])
    unless project.client_project? && project.client_authorized?(current_user)
      redirect_to client_project_path(project.share_token), alert: "Sign in with the invited account to subscribe."
      return
    end

    subscription = project.project_subscriptions.find_or_initialize_by(email: current_user.email.downcase)
    if subscription.save
      redirect_to client_project_path(project.share_token), notice: "You’ll receive the daily activity recap for this project."
    else
      redirect_to client_project_path(project.share_token), alert: subscription.errors.full_messages.to_sentence
    end
  end
end
