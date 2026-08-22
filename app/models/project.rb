class Project < ApplicationRecord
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
  has_many :project_activities, -> { order(occurred_at: :desc) }, dependent: :destroy
  has_many :notifications, dependent: :destroy
  has_many :project_notes, -> { order(created_at: :desc) }, dependent: :destroy
  has_many :ai_generations, dependent: :destroy
  has_one :github_repository, dependent: :destroy
  has_one :autonomous_build, dependent: :destroy
  has_many :project_secrets, dependent: :destroy
  has_many :change_requests, -> { order(created_at: :desc) }, dependent: :destroy
  has_many :purchases, dependent: :destroy
  has_one :subscription, dependent: :destroy
  has_many_attached :resources

  enum :role_type, { developer: 0, designer: 1, other: 2 }, default: :developer
  enum :visibility, { public_link: 0, private_project: 1 }, default: :private_project
  attribute :demo_url, :string

  validates :name, presence: true, length: { maximum: 120 }
  validates :slug, presence: true
  validates :client_name, length: { maximum: 120 }, allow_blank: true
  validates :other_role, presence: true, if: :other?
  validates :resource_url, length: { maximum: 2_048 }, allow_blank: true
  validates :demo_url, length: { maximum: 2_048 }, allow_blank: true
  validates :description, length: { maximum: 10_000 }, allow_blank: true
  validate :resource_url_is_http
  validate :demo_url_is_http
  validate :resources_are_supported
  validate :project_name_available
  validate :portfolio_requires_completed_project
  validate :hire_feature_requires_admin

  before_validation :set_slug_from_name, if: -> { name_changed? || slug.blank? }
  before_validation :enforce_private_visibility
  before_validation :default_client_name

  def ai_allowance_tier
    :standard
  end

  def ai_generation_limits
    Rails.application.config.x.ai.limits.fetch(ai_allowance_tier)
  end

  def context_name
    client_name.presence || "My project"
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
    user.present? && creator == user
  end

  def record_activity(user, action, subject, detail = nil, trackable: nil, occurred_at: Time.current)
    project_activities.create!(user: user, action: action, subject: subject, detail: detail, trackable: trackable, occurred_at: occurred_at)
  end

  def latest_activity_for(record)
    project_activities.find do |activity|
      activity.trackable_type == record.class.base_class.name && activity.trackable_id == record.id
    end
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

  def enforce_private_visibility
    self.visibility = :private_project
  end

  def default_client_name
    self.client_name = "My project" if client_name.blank?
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
