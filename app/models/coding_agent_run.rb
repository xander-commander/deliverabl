class CodingAgentRun < ApplicationRecord
  belongs_to :ai_generation
  belongs_to :milestone
  belongs_to :build_environment

  enum :status, { in_progress: 0, succeeded: 1, failed: 2 }
end
