class ChangeRequestsController < ApplicationController
  before_action :authenticate_user!
  before_action :set_project

  def create
    change_request = @project.change_requests.new(change_request_params.merge(user: current_user))
    if change_request.save
      change_request.project_notes = @project.project_notes.where(id: Array(params.dig(:change_request, :note_ids)))
      @project.record_activity(current_user, "submitted", "change request", change_request.kind.humanize)
      redirect_to project_path(@project), notice: "Request submitted. Deliverabl will review it and structure the work."
    else
      redirect_to project_path(@project), alert: change_request.errors.full_messages.to_sentence
    end
  end

  # Summarizes the request into plain language and a concrete list of work —
  # the required "show what will be performed" step before any $10 charge.
  # A distinct, explicit action from submission, matching the same pattern as
  # MilestoneProposalsController's separate generate step.
  def scope
    change_request = @project.change_requests.find(params[:id])
    Ai::ScopeChangeRequest.new(change_request: change_request).call.tap do |scope|
      change_request.update!(scope_summary: scope[:summary], scoped_item_names: scope[:item_names], scoped_at: Time.current, status: :scoped)
    end
    redirect_to project_path(@project), notice: "Here's what Deliverabl will do — review it and approve to start."
  rescue Ai::Error => error
    redirect_to project_path(@project), alert: error.message
  end

  def approve
    change_request = @project.change_requests.scoped.find(params[:id])
    unless @project.autonomous_build&.ready?
      redirect_to project_path(@project), alert: "Your project needs to finish its initial build before a fix can be approved."
      return
    end

    checkout_url = Purchases::ChargeStep.new(
      change_request: change_request,
      success_url: confirmation_project_change_request_url(@project, change_request),
      cancel_url: project_url(@project)
    ).call
    redirect_to checkout_url, allow_other_host: true
  rescue Stripe::Client::Error => error
    redirect_to project_path(@project), alert: "We couldn't start checkout: #{error.message}"
  end

  def confirmation
    redirect_to project_path(@project), notice: "Thanks — we're confirming your payment now. Your fix will start automatically once it's through."
  end

  private

  def set_project
    @project = current_user.projects.find(params[:project_id])
  end

  def change_request_params
    params.require(:change_request).permit(:kind, :description, :desired_outcome, :preserve_notes, :inspiration_reference, resources: [])
  end
end
