module Ai
  class StartProjectPlanGeneration
    def initialize(project:, user:, requirements:, documents: [], notes: [])
      @project = project
      @user = user
      @requirements = requirements.to_s.strip
      @documents = Array(documents)
      @notes = Array(notes)
    end

    def call
      validate!
      clear_stale_generation!
      if project.ai_generations.pending.project_plan.exists?
        raise Error, "Deliverabl is already building a roadmap for this project."
      end

      generation = Quota.reserve!(
        project: project,
        user: user,
        feature: :project_plan,
        source_note_ids: notes.map(&:id),
        source_document_ids: documents.map(&:id),
        request_payload: { requirements: requirements, document_ids: documents.map(&:id), note_ids: notes.map(&:id) }
      )
      GenerateProjectPlanJob.perform_later(generation.id)
      generation
    rescue ActiveRecord::RecordNotUnique
      raise Error, "Deliverabl is already building a roadmap for this project."
    rescue ActiveJob::EnqueueError
      generation&.update!(status: :failed, error_code: "enqueue_error", completed_at: Time.current)
      raise Error, "The roadmap could not be queued. Please try again."
    end

    private

    attr_reader :project, :user, :requirements, :documents, :notes

    def validate!
      if requirements.blank? && documents.empty? && notes.empty?
        raise Error, "Add project context or select at least one uploaded source before generating a plan."
      end
      if requirements.length > GenerateProjectPlan::MAX_CONTEXT_LENGTH
        raise Error, "Requirements must be #{GenerateProjectPlan::MAX_CONTEXT_LENGTH.to_fs(:delimited)} characters or fewer."
      end
    end

    def clear_stale_generation!
      project.ai_generations.pending.project_plan.find_each(&:mark_stale_failed!)
    end
  end
end
