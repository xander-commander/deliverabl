class AiGeneration < ApplicationRecord
  belongs_to :project
  belongs_to :user

  enum :feature, { project_plan: 0, milestone_proposal: 1, additional_milestone: 2, requirements_generation: 3 }
  enum :status, { pending: 0, succeeded: 1, failed: 2 }

  validates :generated_at, presence: true
end
