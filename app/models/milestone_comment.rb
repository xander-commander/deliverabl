class MilestoneComment < ApplicationRecord
  belongs_to :milestone, inverse_of: :milestone_comments, touch: true
  belongs_to :user

  validates :body, presence: true, length: { maximum: 2_000 }
end
