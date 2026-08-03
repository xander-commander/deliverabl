class MilestoneItem < ApplicationRecord
  belongs_to :milestone, inverse_of: :milestone_items, touch: true

  validates :name, presence: true, length: { maximum: 160 }
  validates :position, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
end
