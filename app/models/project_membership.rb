class ProjectMembership < ApplicationRecord
  belongs_to :project
  belongs_to :user, optional: true

  enum :role, { viewer: 0, commenter: 1, collaborator: 2 }, default: :viewer

  normalizes :email, with: ->(email) { email.strip.downcase }
  validates :email, presence: true, format: { with: URI::MailTo::EMAIL_REGEXP }, uniqueness: { scope: :project_id, case_sensitive: false }
  validates :role, inclusion: { in: roles.keys }

  before_validation :link_existing_user

  private

  def link_existing_user
    self.user ||= User.find_by("lower(email) = ?", email.downcase) if email.present?
  end
end
