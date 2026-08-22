class AiGeneration < ApplicationRecord
  PROJECT_PLAN_STALE_AFTER = 3.minutes

  belongs_to :project
  belongs_to :user

  enum :feature, { project_plan: 0, milestone_proposal: 1, additional_milestone: 2, requirements_generation: 3, milestone_implementation_prompt: 4, benchmark_research: 5, coding_milestone_execution: 6, milestone_verification: 7, requirements_coverage_review: 8, category_quality_review: 9, change_request_scope: 10 }
  enum :status, { pending: 0, succeeded: 1, failed: 2 }

  validates :generated_at, presence: true

  scope :unapplied, -> { where(applied_at: nil) }

  def stale_project_plan?
    project_plan? && pending? && generated_at < PROJECT_PLAN_STALE_AFTER.ago
  end

  def mark_stale_failed!
    update!(status: :failed, error_code: "generation_stalled", completed_at: Time.current) if stale_project_plan?
  end

  def project_plan_failure_message
    case error_code
    when "generation_stalled", "performance_error"
      "Deliverabl couldn’t finish this roadmap within the safe generation window."
    when "invalid_response_error"
      "The generated roadmap didn’t pass Deliverabl’s final quality checks."
    when "provider_error"
      "The roadmap service was temporarily unavailable."
    when "enqueue_error"
      "Deliverabl couldn’t start this roadmap generation."
    else
      "Deliverabl couldn’t finish this roadmap because of an unexpected error."
    end
  end
end
