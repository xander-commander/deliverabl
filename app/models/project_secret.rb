class ProjectSecret < ApplicationRecord
  RAILS_MASTER_KEY = "rails_master_key"
  SAMPLE_ACCOUNT_PASSWORD = "sample_account_password"
  KINDS = [ RAILS_MASTER_KEY, SAMPLE_ACCOUNT_PASSWORD ].freeze

  belongs_to :project

  encrypts :value

  validates :kind, presence: true, inclusion: { in: KINDS }
  validates :value, presence: true
  validates :kind, uniqueness: { scope: :project_id }

  # Defense in depth on top of ActiveRecord::Encryption: never let the plaintext
  # leak through #inspect, logs, or accidental to_s/to_json calls.
  self.filter_attributes += [ :value ]
end
