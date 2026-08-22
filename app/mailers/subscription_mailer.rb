class SubscriptionMailer < ApplicationMailer
  def canceled
    @subscription = params[:subscription]
    @project = @subscription.project
    mail(to: @project.creator.email, subject: "Your Deliverabl subscription for #{@project.name} is canceled")
  end
end
