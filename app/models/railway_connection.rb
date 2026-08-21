class RailwayConnection < ApplicationRecord
  belongs_to :user

  encrypts :access_token
  encrypts :refresh_token

  validates :external_account_id, presence: true, uniqueness: { scope: :user_id }

  # Defense in depth on top of ActiveRecord::Encryption — never let a token leak
  # through #inspect, logs, or accidental to_s/to_json calls.
  self.filter_attributes += [ :access_token, :refresh_token ]

  def active?
    revoked_at.nil?
  end

  def expired?
    access_token_expires_at.present? && access_token_expires_at <= Time.current
  end

  def mark_revoked!
    update!(revoked_at: Time.current, access_token: nil, refresh_token: nil)
  end
end
