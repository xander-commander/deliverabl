class ProjectNote < ApplicationRecord
  belongs_to :project, touch: true
  belongs_to :user

  validates :body, presence: true, length: { maximum: 10_000 }
end
