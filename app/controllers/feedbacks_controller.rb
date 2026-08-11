class FeedbacksController < ApplicationController
  before_action :authenticate_user!

  def index
    @feedbacks = current_user.feedbacks.order(created_at: :desc)
  end

  def new
    @feedback = current_user.feedbacks.new(category: params[:category] || :feedback)
  end

  def create
    @feedback = current_user.feedbacks.new(feedback_params)
    if @feedback.save
      redirect_to feedbacks_path, notice: "Thanks—your #{@feedback.category_label.downcase} was sent."
    else
      render :new, status: :unprocessable_content
    end
  end

  private

  def feedback_params
    params.require(:feedback).permit(:category, :message)
  end
end
