class ProjectSubscriptionsController < ApplicationController
  def create
    project = Project.find_by!(share_token: params[:share_token])
    if project.private_project? && !project.client_authorized?(current_user)
      redirect_to client_project_path(project.share_token), alert: "Sign in with the invited account to subscribe."
      return
    end

    subscription = project.project_subscriptions.find_or_initialize_by(email: params[:email].to_s.strip.downcase)
    if subscription.save
      redirect_to client_project_path(project.share_token), notice: "You’ll receive email updates for this project."
    else
      redirect_to client_project_path(project.share_token), alert: subscription.errors.full_messages.to_sentence
    end
  end
end
