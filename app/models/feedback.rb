class Feedback < ApplicationRecord
  belongs_to :user

  enum :category, { suggestion: 0, feedback: 1 }, default: :suggestion
  enum :status, { new_submission: 0, reviewed: 1, closed: 2 }, default: :new_submission

  validates :message, presence: true, length: { maximum: 2_000 }
end
