module Admin
  class FeedbacksController < BaseController
    def update
      feedback = Feedback.find(params[:id])
      feedback.update!(params.require(:feedback).permit(:status))
      redirect_to admin_root_path, notice: "Feedback status updated."
    end
  end
end
