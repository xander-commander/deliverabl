class User < ApplicationRecord
  CURRENT_TERMS_VERSION = "2026-08-18"
  RESERVED_USERNAMES = %w[admin dashboard feedbacks github requests pages projects users p up hire privacy showcase].freeze

  attr_accessor :terms_accepted

  # Include default devise modules. Others available are:
  # :confirmable, :lockable, :timeoutable, :trackable and :omniauthable
  devise :database_authenticatable, :registerable,
         :recoverable, :rememberable, :validatable

  enum :role, { member: 0, admin: 2 }, default: :member

  has_many :projects, foreign_key: :creator_id, inverse_of: :creator, dependent: :destroy
  has_many :feedbacks, dependent: :destroy
  has_many :milestone_comments, dependent: :destroy
  has_many :project_memberships, dependent: :nullify
  has_many :project_notes, dependent: :destroy
  has_many :ai_generations, dependent: :destroy
  has_many :project_activities, dependent: :nullify
  has_many :project_applications, dependent: :destroy
  has_many :notifications, dependent: :destroy
  has_many :github_installations, dependent: :destroy
  has_many :railway_connections, dependent: :destroy
  has_many :terms_acceptances, dependent: :destroy
  has_one_attached :avatar

  validates :full_name, presence: true, length: { maximum: 100 }
  validates :username, presence: true, length: { in: 3..30 },
    format: { with: /\A[a-z0-9_]+\z/, message: "can only use lowercase letters, numbers, and underscores" },
    uniqueness: { case_sensitive: false }, exclusion: { in: RESERVED_USERNAMES }
  validates :time_zone, inclusion: { in: ActiveSupport::TimeZone.all.map(&:name) }
  validates :business_name, length: { maximum: 120 }, allow_blank: true
  validates :website_url, length: { maximum: 2_048 }, allow_blank: true
  validate :website_url_is_http
  validates :terms_accepted, acceptance: { accept: "1", allow_nil: false }, on: :create
  validates :terms_accepted_at, :terms_version, presence: true, on: :create

  before_validation :record_terms_acceptance, on: :create
  before_validation :normalize_username
  before_validation :promote_first_user, on: :create
  after_update :move_private_project_access, if: :saved_change_to_email?

  def display_name
    return email.split("@").first if full_name.blank?

    parts = full_name.split
    [ parts.first, ("#{parts.last.first}." if parts.many?) ].compact.join(" ")
  end

  def accessible_projects
    return Project.all if admin?

    Project.where(creator_id: id).or(shared_projects)
  end

  def shared_projects
    invited_ids = ProjectMembership.where(email: email.downcase).select(:project_id)
    Project.where.not(creator_id: id).where("lower(client_email) = ? OR projects.id IN (?)", email.downcase, invited_ids)
  end

  def public_profile?
    !profile_private?
  end

  private

  def website_url_is_http
    return if website_url.blank?

    uri = URI.parse(website_url)
    errors.add(:website_url, "must start with http:// or https://") unless uri.is_a?(URI::HTTP) && uri.host.present?
  rescue URI::InvalidURIError
    errors.add(:website_url, "must be a valid web address")
  end

  def normalize_username
    self.username = username.to_s.strip.downcase
  end


  def record_terms_acceptance
    return unless terms_accepted == "1"

    self.terms_accepted_at ||= Time.current
    self.terms_version ||= CURRENT_TERMS_VERSION
  end

  def promote_first_user
    self.role = :admin unless User.exists?
  end

  def move_private_project_access
    previous_email, current_email = saved_change_to_email
    Project.where("lower(client_email) = ?", previous_email.downcase).update_all(client_email: current_email.downcase, updated_at: Time.current)
  end
end
