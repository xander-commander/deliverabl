class HireInquiry < ApplicationRecord
  validates :name, :work_needed, presence: true
  validates :email, presence: true, format: { with: URI::MailTo::EMAIL_REGEXP }
  validates :name, :company, :budget, :timeline, length: { maximum: 160 }, allow_blank: true
  validates :work_needed, length: { maximum: 5_000 }
end
