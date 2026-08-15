class MilestoneItem < ApplicationRecord
  belongs_to :milestone, inverse_of: :milestone_items, touch: true

  validates :name, presence: true, length: { maximum: 160 }
  validates :position, numericality: { only_integer: true, greater_than_or_equal_to: 0 }

  after_save :synchronize_milestone_status, if: :saved_change_to_completed?
  after_destroy :synchronize_milestone_status

  private

  def synchronize_milestone_status
    milestone.synchronize_status_from_items!
  end
end
