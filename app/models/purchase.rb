class Purchase < ApplicationRecord
  # Bumped by hand whenever the Terms of Use / Refund Policy text changes
  # materially — mirrors User::CURRENT_TERMS_VERSION's simple date-string
  # versioning rather than introducing a full version-history table.
  TERMS_VERSION = "2026-08-22".freeze
  REFUND_POLICY_VERSION = "2026-08-22".freeze

  belongs_to :project
  belongs_to :user
  belongs_to :change_request, optional: true

  enum :kind, { build_and_subscription: 0, step: 1 }
  enum :status, { pending: 0, paid: 1, failed: 2 }

  validates :amount_cents, numericality: { greater_than: 0 }
  validates :consented_at, presence: true

  def self.record_consent!(user:, project:, kind:, amount_cents:, currency: Rails.application.config.x.pricing.currency, product_price_cents: nil, subscription_price_cents: nil, billing_interval: nil, change_request: nil)
    create!(
      user: user, project: project, kind: kind, amount_cents: amount_cents, currency: currency,
      consented_at: Time.current, terms_version: TERMS_VERSION, refund_policy_version: REFUND_POLICY_VERSION,
      product_price_cents: product_price_cents, subscription_price_cents: subscription_price_cents, billing_interval: billing_interval,
      change_request: change_request
    )
  end
end
