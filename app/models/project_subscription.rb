class ProjectSubscription < ApplicationRecord
  belongs_to :project

  normalizes :email, with: ->(email) { email.strip.downcase }

  validates :email, presence: true, format: { with: URI::MailTo::EMAIL_REGEXP },
                    uniqueness: { scope: :project_id, case_sensitive: false }
end
