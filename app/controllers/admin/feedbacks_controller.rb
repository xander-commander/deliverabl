module Admin
  class FeedbacksController < BaseController
    def update
      feedback = Feedback.find(params[:id])
      feedback.update!(params.require(:feedback).permit(:status, :admin_response))
      redirect_to admin_root_path, notice: "Feedback response updated."
    end

    def destroy
      feedback = Feedback.find(params[:id])
      feedback.destroy!
      redirect_to admin_root_path, notice: "Feedback deleted."
    end
  end
end
