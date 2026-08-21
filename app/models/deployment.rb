class Deployment < ApplicationRecord
  # provider/plan/region are DATA, not orchestration logic — AutonomousBuild and
  # Autonomous::Phases::Deploying never branch on which provider or plan this is;
  # they only call Hosting::Provider's interface. This is what lets production
  # hosting economics/provider choice change later without touching the pipeline.
  belongs_to :autonomous_build

  enum :provider, { render: 0, railway: 1 }
  enum :status, { provisioning: 0, live: 1, failed: 2, torn_down: 3 }

  def healthy?
    live? && health_checked_at.present?
  end
end
