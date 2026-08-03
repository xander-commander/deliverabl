class User < ApplicationRecord
  CURRENT_TERMS_VERSION = "2026-08-02"

  attr_accessor :terms_accepted

  # Include default devise modules. Others available are:
  # :confirmable, :lockable, :timeoutable, :trackable and :omniauthable
  devise :database_authenticatable, :registerable,
         :recoverable, :rememberable, :validatable

  validates :full_name, presence: true, length: { maximum: 100 }, on: :create
  validates :terms_accepted, acceptance: { accept: "1", allow_nil: false }, on: :create
  validates :terms_accepted_at, :terms_version, presence: true, on: :create

  before_validation :record_terms_acceptance, on: :create

  private

  def record_terms_acceptance
    return unless terms_accepted == "1"

    self.terms_accepted_at ||= Time.current
    self.terms_version ||= CURRENT_TERMS_VERSION
  end
end
