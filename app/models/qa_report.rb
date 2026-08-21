class QaReport < ApplicationRecord
  belongs_to :autonomous_build
  belongs_to :milestone, optional: true
  belongs_to :generation, class_name: "AiGeneration", optional: true

  enum :kind, { milestone_verification: 0, final_audit: 1 }
  enum :status, { passed: 0, failed: 1 }

  def failing_checks
    findings
  end
end
