class Milestone < ApplicationRecord
  SCREENSHOT_TYPES = Project::MATERIAL_IMAGE_TYPES
  SCREENSHOT_MAX_SIZE = Project::MATERIAL_MAX_SIZE
  belongs_to :project, inverse_of: :milestones, touch: true
  has_many :milestone_items, -> { order(:position, :created_at) }, dependent: :destroy, inverse_of: :milestone
  has_many :milestone_comments, -> { order(:created_at) }, dependent: :destroy, inverse_of: :milestone
  has_many_attached :screenshots

  enum :status, { upcoming: 0, current: 1, completed: 2 }, default: :upcoming

  validates :name, presence: true, length: { maximum: 120 }
  validates :position, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validate :screenshots_are_supported_media

  before_save :record_completion_time, if: :will_save_change_to_status?

  private

  def record_completion_time
    self.completed_at = completed? ? (completed_at || Time.current) : nil
  end

  def screenshots_are_supported_media
    screenshots.each do |media|
      errors.add(:screenshots, "must be a JPEG, PNG, or WebP image") unless SCREENSHOT_TYPES.include?(media.content_type)
      errors.add(:screenshots, "must be 10 MB or smaller") if media.byte_size > SCREENSHOT_MAX_SIZE
    end
  end
end
