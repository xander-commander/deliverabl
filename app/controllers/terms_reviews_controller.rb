class TermsReviewsController < ApplicationController
  before_action :authenticate_user!

  # The mandatory review-and-accept step shown once, right after signup, before a
  # customer can do anything else in Deliverabl — see ApplicationController's
  # require_terms_review! before_action. Reuses the generic TermsAcceptance model/
  # TermsAcceptancesController so the same mechanism can gate a future purchase
  # flow too, without new acceptance-tracking infrastructure.
  def show
    @post_terms_review_path = session[:post_terms_review_path]
  end
end
