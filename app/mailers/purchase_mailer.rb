class PurchaseMailer < ApplicationMailer
  def receipt
    @purchase = params[:purchase]
    @project = @purchase.project
    mail(to: @purchase.user.email, subject: "Your Deliverabl receipt — #{ActiveSupport::NumberHelper.number_to_currency(@purchase.amount_cents / 100.0)}")
  end
end
