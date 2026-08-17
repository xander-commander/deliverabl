class AiGeneration < ApplicationRecord
  PROJECT_PLAN_STALE_AFTER = 3.minutes

  belongs_to :project
  belongs_to :user

  enum :feature, { project_plan: 0, milestone_proposal: 1, additional_milestone: 2, requirements_generation: 3, milestone_implementation_prompt: 4 }
  enum :status, { pending: 0, succeeded: 1, failed: 2 }

  validates :generated_at, presence: true

  scope :unapplied, -> { where(applied_at: nil) }

  def stale_project_plan?
    project_plan? && pending? && generated_at < PROJECT_PLAN_STALE_AFTER.ago
  end

  def mark_stale_failed!
    update!(status: :failed, error_code: "generation_stalled", completed_at: Time.current) if stale_project_plan?
  end
end
