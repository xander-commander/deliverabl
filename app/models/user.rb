class User < ApplicationRecord
  CURRENT_TERMS_VERSION = "2026-08-02"

  attr_accessor :terms_accepted

  # Include default devise modules. Others available are:
  # :confirmable, :lockable, :timeoutable, :trackable and :omniauthable
  devise :database_authenticatable, :registerable,
         :recoverable, :rememberable, :validatable

  enum :role, { creator: 0, client: 1, admin: 2 }, default: :creator

  has_many :projects, foreign_key: :creator_id, inverse_of: :creator, dependent: :destroy
  has_many :feedbacks, dependent: :destroy

  validates :full_name, presence: true, length: { maximum: 100 }, if: -> { creator? || admin? }
  validates :full_name, length: { maximum: 100 }, allow_blank: true
  validates :terms_accepted, acceptance: { accept: "1", allow_nil: false }, on: :create
  validates :terms_accepted_at, :terms_version, presence: true, on: :create

  before_validation :record_terms_acceptance, on: :create
  before_validation :promote_first_user, on: :create
  after_update :move_private_project_access, if: -> { client? && saved_change_to_email? }

  def display_name
    return email.split("@").first if full_name.blank?

    parts = full_name.split
    [ parts.first, ("#{parts.last.first}." if parts.many?) ].compact.join(" ")
  end

  def accessible_projects
    return Project.all if admin?
    return projects if creator?

    Project.where("lower(client_email) = ?", email.downcase)
  end

  private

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
