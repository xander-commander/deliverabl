class Subscription < ApplicationRecord
  belongs_to :project

  enum :status, { active: 0, canceled: 1, past_due: 2 }

  validates :stripe_subscription_id, presence: true, uniqueness: true

  # Gates ongoing platform actions (starting a new Step, redeploying) — never
  # gates read-only access to the customer's own code/data. A canceled
  # subscription still counts as usable through the paid period it already
  # covers (cancel_at_period_end, not immediate loss of access).
  def usable?
    active? || (canceled? && current_period_end.present? && current_period_end.future?)
  end
end
