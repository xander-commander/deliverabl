class ProjectActivity < ApplicationRecord
  belongs_to :project
  belongs_to :user, optional: true

  validates :action, :subject, :occurred_at, presence: true
end
