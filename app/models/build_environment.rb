class BuildEnvironment < ApplicationRecord
  STALE_AFTER = 30.minutes

  belongs_to :autonomous_build
  has_many :coding_agent_runs, dependent: :destroy

  enum :provider, { codespace: 0 }
  enum :status, { provisioning: 0, ready: 1, suspended: 2, terminated: 3, failed: 4 }

  def reusable?
    (provisioning? || ready? || suspended?) && !stale?
  end

  def stale?
    last_used_at.present? && last_used_at < STALE_AFTER.ago
  end

  def touch_used!
    update!(last_used_at: Time.current)
  end
end
