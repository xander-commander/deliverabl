class Project < ApplicationRecord
  GIG_PLATFORMS = [ "Upwork", "Fiverr", "Toptal", "Freelancer.com", "Contra", "Other" ].freeze

  belongs_to :creator, class_name: "User", inverse_of: :projects
  has_many :milestones, -> { order(:position, :created_at) }, dependent: :destroy, inverse_of: :project
  has_many :project_subscriptions, dependent: :destroy
  has_many :project_memberships, dependent: :destroy
  has_many :project_activities, -> { order(occurred_at: :desc) }, dependent: :destroy
  has_many :project_notes, -> { order(created_at: :desc) }, dependent: :destroy
  has_many_attached :resources

  enum :source_type, { organic: 0, gig_platform: 1 }, default: :organic
  enum :role_type, { developer: 0, designer: 1, other: 2 }, default: :developer
  enum :visibility, { public_link: 0, private_project: 1 }, default: :private_project
  enum :project_kind, { client_project: 0, personal_project: 1, education_project: 2, coop_project: 3 }, default: :client_project
  enum :client_access, { view_only: 0, view_and_comment: 1 }, default: :view_only

  validates :name, presence: true, length: { maximum: 120 }
  validates :slug, presence: true
  validates :client_name, presence: true, length: { maximum: 120 }, unless: :personal_project?
  validates :gig_platform, inclusion: { in: GIG_PLATFORMS }, allow_blank: true
  validates :gig_platform, presence: true, if: :gig_platform?
  validates :other_role, presence: true, if: :other?
  validates :client_email, format: { with: URI::MailTo::EMAIL_REGEXP }, allow_blank: true
  validates :share_token, presence: true, uniqueness: true
  validate :resources_are_within_size_limit
  validate :project_name_available

  before_validation :ensure_share_token
  before_validation :set_slug_from_name, if: -> { name_changed? || slug.blank? }
  before_validation :enforce_private_visibility
  before_validation :set_personal_defaults, if: :personal_project?

  def project_kind_label
    return "Personal project" if personal_project?
    return "Co-op project" if coop_project?
    return "Teacher / student project" if education_project?

    "Client project"
  end

  def context_name
    personal_project? ? "My project" : client_name
  end

  def shareable?
    !personal_project?
  end

  def client_authorized?(user)
    user.present? && (creator == user || membership_for(user).present? || client_email.present? && client_email.casecmp?(user.email))
  end

  def client_access_label
    view_and_comment? ? "View and comment" : "View only"
  end

  def comments_enabled?
    project_memberships.where(role: [ :commenter, :collaborator ]).exists? || client_email.present? && view_and_comment?
  end

  def membership_for(user)
    return unless user

    project_memberships.find { |membership| membership.user_id == user.id || membership.email.casecmp?(user.email) }
  end

  def collaborator?(user)
    membership_for(user)&.collaborator?
  end

  def can_comment?(user)
    return false unless comments_enabled?
    return true if creator == user
    membership = membership_for(user)
    membership&.commenter? || membership&.collaborator? || (client_email.present? && client_email.casecmp?(user.email) && view_and_comment?)
  end

  def record_activity(user, action, subject, detail = nil, trackable: nil, occurred_at: Time.current)
    project_activities.create!(user: user, action: action, subject: subject, detail: detail, trackable: trackable, occurred_at: occurred_at)
  end

  def latest_activity_for(record)
    project_activities.find do |activity|
      activity.trackable_type == record.class.base_class.name && activity.trackable_id == record.id
    end
  end

  def project_team
    [ creator, *project_memberships.select(&:collaborator?).filter_map(&:user) ].uniq
  end

  def tracker_team_name
    project_team.map(&:display_name).to_sentence
  end

  def invited_account_created?
    client_email.present? && User.exists?([ "lower(email) = ?", client_email.downcase ])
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

  def daily_recap_recipients
    emails = [ creator.email ]
    emails.concat(project_memberships.pluck(:email))
    emails << client_email if client_project?
    emails.concat(project_subscriptions.pluck(:email))
    emails.compact_blank.map(&:downcase).uniq
  end

  private

  def set_slug_from_name
    self.slug = name.to_s.parameterize
    self.slug = "project" if slug.blank?
  end

  def project_name_available
    return if creator.blank? || slug.blank?

    conflict = creator.projects.where.not(id: id).where(slug: slug).exists?
    errors.add(:name, "is already in use in your workspace") if conflict
  end

  def ensure_share_token
    self.share_token ||= SecureRandom.urlsafe_base64(18)
  end

  def enforce_private_visibility
    self.visibility = :private_project
  end

  def set_personal_defaults
    self.client_name = "My project"
    self.source_type = :organic
    self.gig_platform = nil
  end

  def resources_are_within_size_limit
    resources.each do |resource|
      errors.add(:resources, "must be images") unless resource.content_type&.start_with?("image/")
      errors.add(:resources, "must be smaller than 50 MB") if resource.byte_size > 50.megabytes
    end
  end
end
