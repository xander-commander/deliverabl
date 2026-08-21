class TermsAcceptancesController < ApplicationController
  before_action :authenticate_user!

  # Generic, reusable acceptance-recording step — not Railway-specific. Any flow
  # that needs a "review and accept" checkpoint (connecting Railway today; a
  # future purchase/checkout flow) posts here with which policy was agreed to and
  # where to return, rather than each flow inventing its own acceptance storage.
  def create
    kind = params.require(:kind)
    raise ActionController::BadRequest, "Unknown terms kind" unless TermsAcceptance.kinds.key?(kind)

    TermsAcceptance.record!(user: current_user, kind: kind)
    redirect_to safe_return_to, notice: "Thanks — that's recorded."
  end

  private

  def safe_return_to
    candidate = params[:return_to].to_s
    return root_path unless candidate.start_with?("/") && !candidate.start_with?("//")

    candidate
  end
end
