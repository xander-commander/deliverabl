class Milestone < ApplicationRecord
  SCREENSHOT_TYPES = Project::MATERIAL_IMAGE_TYPES
  SCREENSHOT_MAX_SIZE = Project::MATERIAL_MAX_SIZE
  belongs_to :project, inverse_of: :milestones, touch: true
  has_many :milestone_items, -> { order(:position, :created_at) }, dependent: :destroy, inverse_of: :milestone
  has_many :milestone_comments, -> { order(:created_at) }, dependent: :destroy, inverse_of: :milestone
  has_many :coding_agent_runs, dependent: :destroy
  has_many :qa_reports, dependent: :destroy
  has_many_attached :screenshots

  enum :status, { upcoming: 0, current: 1, completed: 2 }, default: :upcoming

  validates :name, presence: true, length: { maximum: 120 }
  validates :video_url, length: { maximum: 2_048 }, allow_blank: true
  validates :position, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validate :screenshots_are_supported_media
  validate :video_url_is_http

  before_save :record_completion_time, if: :will_save_change_to_status?
  after_update :synchronize_items_with_manual_status, if: :saved_change_to_status?

  def progress_percentage
    return completed? ? 100 : 0 if milestone_items.empty?

    ((milestone_items.count(&:completed?).to_f / milestone_items.size) * 100).round
  end

  def synchronize_status_from_items!
    reload
    items = milestone_items.reload
    return if items.empty?

    if items.all?(&:completed?) && !completed?
      update!(status: :completed)
    elsif items.any? { |item| !item.completed? } && completed?
      update_columns(status: self.class.statuses.fetch("current"), completed_at: nil, updated_at: Time.current)
    end
  end

  private

  def record_completion_time
    self.completed_at = completed? ? (completed_at || Time.current) : nil
  end

  def synchronize_items_with_manual_status
    _before, after = saved_change_to_status
    if after.to_s == "completed" || after == self.class.statuses.fetch("completed")
      milestone_items.where(completed: false).update_all(completed: true, updated_at: Time.current)
    elsif milestone_items.exists?
      milestone_items.where(completed: true).update_all(completed: false, updated_at: Time.current)
    end
    milestone_items.reset
  end

  def screenshots_are_supported_media
    screenshots.each do |media|
      errors.add(:screenshots, "must be a JPEG, PNG, or WebP image") unless SCREENSHOT_TYPES.include?(media.content_type)
      errors.add(:screenshots, "must be 10 MB or smaller") if media.byte_size > SCREENSHOT_MAX_SIZE
    end
  end

  def video_url_is_http
    return if video_url.blank?

    uri = URI.parse(video_url)
    errors.add(:video_url, "must start with http:// or https://") unless uri.is_a?(URI::HTTP) && uri.host.present?
  rescue URI::InvalidURIError
    errors.add(:video_url, "must be a valid web address")
  end
end
