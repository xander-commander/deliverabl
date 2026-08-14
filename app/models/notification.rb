class Notification < ApplicationRecord
  belongs_to :user
  belongs_to :project
  belongs_to :project_activity, optional: true

  validates :title, presence: true

  scope :recent_first, -> { order(created_at: :desc, id: :desc) }
  scope :unread, -> { where(read_at: nil) }

  def read?
    read_at.present?
  end
end
