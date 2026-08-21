class Project < ApplicationRecord
  GIG_PLATFORMS = [ "Upwork", "Fiverr", "Toptal", "Freelancer.com", "Contra", "Other" ].freeze
  MATERIAL_IMAGE_TYPES = %w[image/jpeg image/png image/webp].freeze
  MATERIAL_PDF_TYPE = "application/pdf"
  MATERIAL_CSV_TYPES = %w[text/csv application/csv].freeze
  GENERATED_REQUIREMENTS_TYPES = %w[text/markdown text/plain].freeze
  MATERIAL_DOCUMENT_TYPES = ([ MATERIAL_PDF_TYPE ] + MATERIAL_CSV_TYPES + GENERATED_REQUIREMENTS_TYPES).freeze
  MATERIAL_VIDEO_TYPES = %w[video/mp4 video/webm video/quicktime].freeze
  MATERIAL_MAX_SIZE = 10.megabytes
  MATERIAL_MAX_IMAGES = 5
  MATERIAL_MAX_DOCUMENTS = 10

  belongs_to :creator, class_name: "User", inverse_of: :projects
  has_many :milestones, -> { order(:position, :created_at) }, dependent: :destroy, inverse_of: :project
  has_many :project_subscriptions, dependent: :destroy
  has_many :project_memberships, dependent: :destroy
  has_many :project_activities, -> { order(occurred_at: :desc) }, dependent: :destroy
  has_many :notifications, dependent: :destroy
  has_many :project_notes, -> { order(created_at: :desc) }, dependent: :destroy
  has_many :ai_generations, dependent: :destroy
  has_one :github_repository, dependent: :destroy
  has_one :autonomous_build, dependent: :destroy
  has_many :project_secrets, dependent: :destroy
  has_many :change_requests, -> { order(created_at: :desc) }, dependent: :destroy
  has_many :project_applications, foreign_key: :opportunity_id, dependent: :destroy, inverse_of: :opportunity
  has_one :source_application, class_name: "ProjectApplication", foreign_key: :participant_project_id, dependent: :destroy, inverse_of: :participant_project
  belongs_to :source_opportunity, class_name: "Project", optional: true
  has_many :participant_projects, class_name: "Project", foreign_key: :source_opportunity_id, dependent: :nullify, inverse_of: :source_opportunity
  has_many_attached :resources

  enum :source_type, { organic: 0, gig_platform: 1 }, default: :organic
  enum :role_type, { developer: 0, designer: 1, other: 2 }, default: :developer
  enum :visibility, { public_link: 0, private_project: 1 }, default: :private_project
  enum :project_kind, { client_project: 0, personal_project: 1, education_project: 2, coop_project: 3, take_home_project: 4, job_posting: 5 }, default: :client_project
  attribute :opportunity_poster, :integer, default: 0
  enum :opportunity_poster, { company_poster: 0, individual_poster: 1 }, default: :company_poster
  attribute :demo_url, :string
  attribute :project_details_mode, :integer, default: 0
  enum :project_details_mode, { prefilled_details: 0, participant_defined_details: 1 }, default: :prefilled_details
  enum :client_access, { view_only: 0, view_and_comment: 1 }, default: :view_only

  validates :name, presence: true, length: { maximum: 120 }
  validates :slug, presence: true
  validates :client_name, presence: true, length: { maximum: 120 }, unless: -> { personal_project? || opportunity? }
  validates :gig_platform, inclusion: { in: GIG_PLATFORMS }, allow_blank: true
  validates :gig_platform, presence: true, if: :gig_platform?
  validates :other_role, presence: true, if: :other?
  validates :client_email, format: { with: URI::MailTo::EMAIL_REGEXP }, allow_blank: true
  validates :resource_url, length: { maximum: 2_048 }, allow_blank: true
  validates :demo_url, length: { maximum: 2_048 }, allow_blank: true
  validates :description, length: { maximum: 10_000 }, allow_blank: true
  validates :company_name, length: { maximum: 120 }, allow_blank: true
  validates :participant_limit, numericality: { only_integer: true, greater_than: 0, less_than_or_equal_to: 10_000 }, allow_nil: true
  validates :company_name, presence: true, if: -> { job_posting? && company_poster? }
  validates :share_token, presence: true, uniqueness: true
  validate :resource_url_is_http
  validate :demo_url_is_http
  validate :resources_are_supported
  validate :project_name_available
  validate :portfolio_requires_completed_project
  validate :hire_feature_requires_admin

  before_validation :ensure_share_token
  before_validation :set_slug_from_name, if: -> { name_changed? || slug.blank? }
  before_validation :enforce_private_visibility
  before_validation :set_personal_defaults, if: :personal_project?
  before_validation :set_opportunity_defaults, if: :opportunity?

  def project_kind_label
    return "Job posting" if job_posting?
    return "Take-home project" if take_home_project?
    return "Personal project" if personal_project?
    return "Co-op project" if coop_project?

    "Client project"
  end

  def ai_allowance_tier
    :standard
  end

  def ai_generation_limits
    Rails.application.config.x.ai.limits.fetch(ai_allowance_tier)
  end

  def opportunity?
    job_posting? || take_home_project?
  end

  def accepting_participants?
    return false unless opportunity?
    return false if enrollment_deadline.present? && enrollment_deadline < Date.current
    return false if participant_limit.present? && project_applications.where.not(status: :withdrawn).count >= participant_limit

    true
  end

  def enrollment_status_label
    return "Closed" unless accepting_participants?
    return "Closes #{enrollment_deadline.to_fs(:long)}" if enrollment_deadline.present?

    "Open"
  end

  def context_name
    return "My project" if personal_project?
    return opportunity_owner_name if opportunity?

    client_name
  end

  def shareable?
    !personal_project?
  end

  def builder_eligible?
    !opportunity?
  end

  def suggested_repository_name
    normalized = name.to_s.downcase.gsub(/[^a-z0-9._-]+/, "-").gsub(/\A[._-]+|[._-]+\z/, "").squeeze("-")
    normalized.presence || "deliverabl-app"
  end

  def persisted_resource_attachments
    return ActiveStorage::Attachment.none unless persisted?

    ActiveStorage::Attachment.where(record_type: self.class.base_class.name, record_id: id, name: "resources").includes(:blob)
  end

  def self.supported_document?(attachment)
    attachment.blob.content_type.in?(MATERIAL_DOCUMENT_TYPES) || csv_resource?(attachment)
  end

  def self.csv_resource?(attachment)
    MATERIAL_CSV_TYPES.include?(attachment.blob.content_type) || attachment.filename.extension_without_delimiter.to_s.casecmp?("csv")
  end

  def self.supported_planning_source?(attachment)
    supported_document?(attachment) || MATERIAL_IMAGE_TYPES.include?(attachment.blob.content_type)
  end

  def self.requirements_resource?(attachment)
    attachment.resource_type == "requirements"
  end

  def requirements_resources
    persisted_resource_attachments.select { |attachment| self.class.requirements_resource?(attachment) }
  end

  def finalized_generated_requirements
    persisted_resource_attachments
      .where(resource_type: "requirements")
      .joins(:blob)
      .where(active_storage_blobs: { content_type: GENERATED_REQUIREMENTS_TYPES })
      .order(created_at: :desc, id: :desc)
      .first
  end

  def has_requirements?
    if resources.loaded?
      resources.attachments.any? { |attachment| self.class.requirements_resource?(attachment) }
    else
      persisted_resource_attachments.where(resource_type: "requirements").exists?
    end
  end

  # Durable switch for "this project is on the autonomous pipeline" — deliberately
  # NOT derived from autonomous_build.present?, because resetting/retrying a stuck
  # build (an admin action that destroys and recreates the AutonomousBuild row)
  # must never silently re-expose manual milestone editing to the customer.
  def autonomous?
    autonomous_build_enabled?
  end

  def client_authorized?(user)
    user.present? && (creator == user || membership_for(user).present? || client_email.present? && client_email.casecmp?(user.email))
  end

  def client_access_label
    view_and_comment? ? "View and comment" : "View only"
  end

  def comments_enabled?
    member_can_comment = if project_memberships.loaded?
      project_memberships.any? { |membership| membership.commenter? || membership.collaborator? }
    else
      project_memberships.where(role: [ :commenter, :collaborator ]).exists?
    end
    member_can_comment || client_email.present? && view_and_comment?
  end

  def membership_for(user)
    return unless user

    if project_memberships.loaded?
      project_memberships.find { |membership| membership.user_id == user.id || membership.email.casecmp?(user.email) }
    else
      project_memberships.find_by("user_id = ? OR lower(email) = ?", user.id, user.email.downcase)
    end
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

  def progress_percentage
    return 0 if milestones.empty?

    total_units = milestones.sum { |milestone| [ milestone.milestone_items.size, 1 ].max }
    completed_units = milestones.sum do |milestone|
      milestone.milestone_items.empty? ? (milestone.completed? ? 1 : 0) : milestone.milestone_items.count(&:completed?)
    end

    ((completed_units.to_f / total_units) * 100).round
  end

  def complete?
    milestones.any? && progress_percentage == 100
  end

  def portfolio_eligible?
    complete?
  end

  def daily_recap_recipients
    emails = [ creator.email ]
    emails.concat(project_memberships.loaded? ? project_memberships.map(&:email) : project_memberships.pluck(:email))
    emails << client_email if client_project?
    emails.concat(project_subscriptions.loaded? ? project_subscriptions.map(&:email) : project_subscriptions.pluck(:email))
    emails.compact_blank.map(&:downcase).uniq
  end

  def clone_for_participant!(user)
    transaction do
      participant_project = user.projects.create!(
        name: unique_participant_project_name(user),
        client_name: context_name,
        company_name: company_name,
        description: description,
        project_kind: :personal_project,
        role_type: role_type,
        deadline: deadline,
        resource_url: resource_url,
        source_opportunity: self
      )
      if prefilled_details?
        milestones.includes(:milestone_items).each do |milestone|
          copy = participant_project.milestones.create!(name: milestone.name, due_date: milestone.due_date, position: milestone.position, status: :upcoming)
          milestone.milestone_items.each { |item| copy.milestone_items.create!(name: item.name, position: item.position) }
        end
      end
      participant_project.project_memberships.create!(email: creator.email, user: creator, role: :collaborator)
      participant_project
    end
  end

  private

  def unique_participant_project_name(user)
    base = opportunity? ? name : "#{name} submission"
    candidate = base
    suffix = 2
    while user.projects.where(slug: candidate.parameterize).exists?
      candidate = "#{base} #{suffix}"
      suffix += 1
    end
    candidate
  end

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

  def set_opportunity_defaults
    self.company_name = nil if individual_poster?
    self.client_name = opportunity_owner_name
    self.source_type = :organic
    self.gig_platform = nil
  end

  def opportunity_owner_name
    return creator.business_name.presence || creator.display_name if individual_poster? && creator.present?

    company_name.presence || "Opportunity"
  end

  def resource_url_is_http
    validate_http_url(:resource_url)
  end

  def demo_url_is_http
    validate_http_url(:demo_url)
  end

  def validate_http_url(attribute)
    value = public_send(attribute)
    return if value.blank?

    uri = URI.parse(value)
    errors.add(attribute, "must start with http:// or https://") unless uri.is_a?(URI::HTTP) && uri.host.present?
  rescue URI::InvalidURIError
    errors.add(attribute, "must be a valid web address")
  end

  def resources_are_supported
    images = resources.count { |resource| MATERIAL_IMAGE_TYPES.include?(resource.content_type) }
    documents = resources.count { |resource| self.class.supported_document?(resource) }

    resources.each do |resource|
      unless MATERIAL_IMAGE_TYPES.include?(resource.content_type) || self.class.supported_document?(resource)
        message = resource.filename.extension_without_delimiter.to_s.casecmp?("docx") ?
          "must be a PDF. Convert your Word document to PDF, then try again." :
          "must be a JPEG, PNG, WebP, or PDF, or a CSV"
        errors.add(:resources, message)
      end
      errors.add(:resources, "must be 10 MB or smaller") if resource.byte_size > MATERIAL_MAX_SIZE
    end

    errors.add(:resources, "can include at most 5 images per project") if images > MATERIAL_MAX_IMAGES
    errors.add(:resources, "can include at most #{MATERIAL_MAX_DOCUMENTS} PDF or CSV documents per project") if documents > MATERIAL_MAX_DOCUMENTS
  end
  def portfolio_requires_completed_project
    errors.add(:show_on_portfolio, "is only available for completed projects") if show_on_portfolio? && !complete?
  end

  def hire_feature_requires_admin
    errors.add(:featured_on_hire, "can only be managed by an administrator") if featured_on_hire? && creator.present? && !creator.admin?
  end
end
