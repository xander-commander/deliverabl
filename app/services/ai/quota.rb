module Ai
  class Quota
    COUNTED_STATUSES = %i[pending succeeded].freeze

    def self.reserve!(project:, user:, feature:, source_note_ids: [], source_document_ids: [], request_payload: {})
      project.with_lock do
        now = Time.current
        limits = project.ai_generation_limits
        counted = project.ai_generations.where(status: COUNTED_STATUSES)

        if counted.where(generated_at: now.beginning_of_day..now.end_of_day).count >= limits.fetch(:per_day)
          raise QuotaExceededError, "This project has used its #{limits.fetch(:per_day)} generations for today."
        end

        if counted.where(generated_at: now.beginning_of_month..now.end_of_month).count >= limits.fetch(:per_month)
          raise QuotaExceededError, "This project has used its #{limits.fetch(:per_month)} generations for this month."
        end

        project.ai_generations.create!(
          user: user,
          feature: feature,
          status: :pending,
          generated_at: now,
          source_note_ids: source_note_ids,
          source_document_ids: source_document_ids,
          request_payload: request_payload
        )
      end
    end
  end
end
