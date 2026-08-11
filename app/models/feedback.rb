class Feedback < ApplicationRecord
  belongs_to :user

  enum :category, { suggestion: 0, feedback: 1, support: 2 }, default: :feedback
  enum :status, {
    new_submission: 0,
    reviewed: 1,
    closed: 2,
    seen: 3,
    resolved: 4,
    feedback_appreciated: 5
  }, default: :new_submission

  validates :message, presence: true, length: { maximum: 2_000 }
  validates :admin_response, length: { maximum: 2_000 }

  def status_label
    new_submission? ? "Submitted" : status.humanize
  end

  def category_label
    suggestion? ? "Feature request" : category.humanize
  end
end
