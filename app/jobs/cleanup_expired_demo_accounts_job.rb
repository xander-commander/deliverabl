class CleanupExpiredDemoAccountsJob < ApplicationJob
  queue_as :background

  def perform
    User.where(demo_account: true)
      .where("demo_expires_at IS NULL OR demo_expires_at <= ?", Time.current)
      .find_each(batch_size: 100, &:destroy!)
  end
end
