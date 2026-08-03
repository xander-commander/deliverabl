class Milestone < ApplicationRecord
  belongs_to :project, inverse_of: :milestones, touch: true
  has_many :milestone_items, -> { order(:position, :created_at) }, dependent: :destroy, inverse_of: :milestone
  has_many_attached :screenshots

  enum :status, { upcoming: 0, current: 1, completed: 2 }, default: :upcoming

  validates :name, presence: true, length: { maximum: 120 }
  validates :position, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validate :screenshots_are_images

  private

  def screenshots_are_images
    screenshots.each do |screenshot|
      errors.add(:screenshots, "must be image files") unless screenshot.content_type&.start_with?("image/")
      errors.add(:screenshots, "must be smaller than 10 MB") if screenshot.byte_size > 10.megabytes
    end
  end
end
