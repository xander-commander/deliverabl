class Project < ApplicationRecord
  GIG_PLATFORMS = [ "Upwork", "Fiverr", "Toptal", "Freelancer.com", "Contra", "Other" ].freeze

  belongs_to :creator, class_name: "User", inverse_of: :projects
  has_many :milestones, -> { order(:position, :created_at) }, dependent: :destroy, inverse_of: :project
  has_many :project_subscriptions, dependent: :destroy

  enum :source_type, { organic: 0, gig_platform: 1 }, default: :organic
  enum :role_type, { developer: 0, designer: 1, other: 2 }, default: :developer
  enum :visibility, { public_link: 0, private_project: 1 }, default: :public_link

  validates :name, :client_name, presence: true, length: { maximum: 120 }
  validates :gig_platform, inclusion: { in: GIG_PLATFORMS }, allow_blank: true
  validates :gig_platform, presence: true, if: :gig_platform?
  validates :other_role, presence: true, if: :other?
  validates :client_email, format: { with: URI::MailTo::EMAIL_REGEXP }, allow_blank: true
  validates :share_token, presence: true, uniqueness: true

  before_validation :ensure_share_token

  def client_authorized?(user)
    user.present? && (creator == user || client_email.present? && client_email.casecmp?(user.email))
  end

  def progress_percentage
    return 0 if milestones.empty?

    total_units = milestones.sum { |milestone| 1 + milestone.milestone_items.size }
    completed_units = milestones.sum do |milestone|
      if milestone.completed?
        1 + milestone.milestone_items.size
      else
        milestone.milestone_items.count(&:completed?)
      end
    end

    ((completed_units.to_f / total_units) * 100).round
  end

  def complete?
    milestones.any? && progress_percentage == 100
  end

  def notify_subscribers
    project_subscriptions.find_each do |subscription|
      ProjectMailer.with(project: self, email: subscription.email).project_updated.deliver_later
    end
  end

  private

  def ensure_share_token
    self.share_token ||= SecureRandom.urlsafe_base64(18)
  end
end
