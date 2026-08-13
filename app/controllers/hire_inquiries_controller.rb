class HireInquiriesController < ApplicationController
  def create
    @hire_inquiry = HireInquiry.new(hire_inquiry_params)
    if @hire_inquiry.save
      redirect_to hire_path, notice: "Thanks — your project inquiry is in. We’ll follow up by email."
    else
      @featured_projects = Project.where(featured_on_hire: true, creator: User.admin)
        .with_attached_resources.includes(:creator, milestones: :milestone_items)
      render "pages/hire", status: :unprocessable_content
    end
  end

  private

  def hire_inquiry_params
    params.require(:hire_inquiry).permit(:name, :email, :company, :work_needed, :budget, :timeline)
  end
end
