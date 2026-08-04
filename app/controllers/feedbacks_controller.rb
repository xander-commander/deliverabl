class FeedbacksController < ApplicationController
  before_action :authenticate_user!

  def new
    @feedback = current_user.feedbacks.new(category: params[:category] || :suggestion)
  end

  def create
    @feedback = current_user.feedbacks.new(feedback_params)
    if @feedback.save
      redirect_to dashboard_path, notice: "Thanks—your #{@feedback.category} was sent."
    else
      render :new, status: :unprocessable_content
    end
  end

  private

  def feedback_params
    params.require(:feedback).permit(:category, :message)
  end
end
