class CleanupExpiredDemoAccountsJob < ApplicationJob
  queue_as :background

  def perform
    User.where(demo_account: true).where("demo_expires_at <= ?", Time.current).destroy_all
  end
end
