class ProjectNote < ApplicationRecord
  belongs_to :project, touch: true
  belongs_to :user
  has_many :change_request_notes, dependent: :destroy
  has_many :change_requests, through: :change_request_notes

  validates :body, presence: true, length: { maximum: 10_000 }
end
