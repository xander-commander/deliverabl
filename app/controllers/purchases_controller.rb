class PurchasesController < ApplicationController
  before_action :authenticate_user!
  before_action :set_project

  def new
  end

  def create
    unless consent_given?
      flash.now[:alert] = "Check the box to agree to the Terms of Use and Refund Policy before continuing."
      render :new, status: :unprocessable_content
      return
    end

    checkout_url = Purchases::Charge.new(
      project: @project, user: current_user,
      success_url: confirmation_project_purchase_url(@project),
      cancel_url: new_project_purchase_url(@project)
    ).call
    redirect_to checkout_url, allow_other_host: true
  rescue Stripe::Client::Error => error
    flash.now[:alert] = "We couldn't start checkout: #{error.message}"
    render :new, status: :unprocessable_content
  end

  def confirmation
    redirect_to project_path(@project), notice: "Thanks — we're confirming your payment now. Your build will start automatically once it's through."
  end

  private

  def set_project
    @project = current_user.projects.find(params[:project_id])
  end

  def consent_given?
    ActiveModel::Type::Boolean.new.cast(params[:consent]) == true
  end
end
