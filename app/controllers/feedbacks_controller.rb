class FeedbacksController < ApplicationController
  before_action :authenticate_user!

  def index
    @feedbacks = current_user.feedbacks.order(created_at: :desc)
  end

  def new
    @category = params[:category] if Feedback.categories.key?(params[:category])
    @feedback = current_user.feedbacks.new(category: @category || :feedback)
  end

  def create
    @feedback = current_user.feedbacks.new(feedback_params)
    if @feedback.save
      redirect_to requests_path, notice: "Thanks—your #{@feedback.category_label.downcase} was sent."
    else
      @category = @feedback.category
      render :new, status: :unprocessable_content
    end
  end

  private

  def feedback_params
    params.require(:feedback).permit(:category, :message)
  end
end
