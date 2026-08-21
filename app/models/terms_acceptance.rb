class TermsAcceptance < ApplicationRecord
  belongs_to :user

  # Deliverabl builds and hands off projects — it isn't a hosting/database
  # platform itself — so these are scoped to what a customer actually agrees to
  # here: how Deliverabl builds/handles their project, and what they may not use
  # it to build. Each kind is recorded and dated independently, mirroring the
  # per-policy "Agreed on <date>" pattern used before connecting a hosting account.
  enum :kind, { terms_and_privacy: 0, acceptable_use_policy: 1 }

  validates :kind, uniqueness: { scope: :user_id }

  def self.record!(user:, kind:)
    acceptance = user.terms_acceptances.find_or_initialize_by(kind: kind)
    acceptance.update!(accepted_at: Time.current)
    acceptance
  end
end
