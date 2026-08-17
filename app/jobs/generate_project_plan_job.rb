class GenerateProjectPlanJob < ApplicationJob
  queue_as :default

  def perform(generation_id)
    generation = AiGeneration.pending.project_plan.find(generation_id)
    generation.update!(started_at: Time.current)
    payload = generation.request_payload
    documents = generation.project.persisted_resource_attachments.where(id: Array(payload["document_ids"]))
    notes = generation.project.project_notes.where(id: Array(payload["note_ids"]))
    requirements = [ payload["requirements"], *notes.map(&:body) ].compact_blank.join("\n\n")

    plan = Ai::GenerateProjectPlan.new(
      project: generation.project,
      user: generation.user,
      requirements: requirements,
      documents: documents,
      client: Rails.application.config.x.ai.client_factory.call,
      generation: generation
    ).call
    plan
  rescue ActiveRecord::RecordNotFound
    nil
  rescue Ai::Error => error
    fail_generation(generation, error.class.name.demodulize.underscore)
  rescue StandardError => error
    fail_generation(generation, "unexpected_error")
    Rails.error.report(error, handled: true)
  end

  private

  def fail_generation(generation, error_code)
    return unless generation&.persisted? && generation.pending?

    generation.update!(status: :failed, error_code: error_code, completed_at: Time.current)
  end
end
