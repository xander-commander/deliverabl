module Ai
  class GenerateAdditionalMilestone < Generation
    MAX_CONTEXT_LENGTH = 20_000
    MAX_OUTPUT_TOKENS = 2_000
    MAX_ITEMS = 12

    SCHEMA = {
      type: "object",
      additionalProperties: false,
      required: %w[milestone],
      properties: {
        milestone: {
          type: "object",
          additionalProperties: false,
          required: %w[name items],
          properties: {
            name: { type: "string", pattern: GenerateProjectPlan::TITLE_PATTERN },
            items: {
              type: "array",
              minItems: 1,
              maxItems: MAX_ITEMS,
              items: {
                type: "object",
                additionalProperties: false,
                required: %w[name],
                properties: { name: { type: "string", pattern: GenerateProjectPlan::ITEM_PATTERN } }
              }
            }
          }
        }
      }
    }.freeze

    INSTRUCTIONS = <<~PROMPT.freeze
      #{PlanningContract::CORE}

      Propose exactly one new outcome-oriented milestone that complements the project's existing milestones.

      Use only the supplied project summary and existing milestone hierarchy. Do not assume access to an original requirements document or regenerate the project plan. Existing structure has strong inertia. Identify one meaningful missing capability, outcome, delivery checkpoint, or next phase that is not already represented. Avoid duplicating, renaming, or reorganizing existing milestones and items.

      Include roughly 3–6 concise, actionable milestone items when appropriate. Use implementation-neutral language and do not invent technical choices, integrations, infrastructure, or requirements absent from the supplied project context. Fold cross-cutting concerns into the milestone items only when they are relevant to the proposed outcome.

      Keep the milestone title between 1 and 120 characters and each item between 1 and 160 characters. Return only data matching the supplied schema.
    PROMPT

    attr_reader :project, :user

    def initialize(project:, user:, client: nil)
      @project = project
      @user = user
      @client = client || Client.new(model: Rails.application.config.x.ai.project_plan_model)
    end

    def call
      raise Error, "Create at least one milestone before generating another milestone." if project.milestones.none?

      with_quota(:additional_milestone) do
        result = @client.generate(
          instructions: INSTRUCTIONS,
          input: project_context,
          schema_name: "deliverabl_additional_milestone",
          schema: SCHEMA,
          feature: :additional_milestone,
          max_output_tokens: MAX_OUTPUT_TOKENS
        )
        [ normalize(result.data), result ]
      end
    end

    private

    def project_context
      context = +"Project: #{project.name}\nDescription: #{project.description.presence || '(none)'}\n\nExisting milestones:\n"
      project.milestones.includes(:milestone_items).each do |milestone|
        entry = "- #{milestone.name} (#{milestone.status})\n"
        milestone.milestone_items.each { |item| entry << "  - #{item.name}\n" }
        remaining = MAX_CONTEXT_LENGTH - context.length
        break unless remaining.positive?

        context << entry.first(remaining)
        break if entry.length > remaining
      end
      context << "(none)\n" if project.milestones.none?
      context
    end

    def normalize(data)
      milestone = data["milestone"] || {}
      {
        existing_milestone_suggestions: [],
        new_milestones: [
          {
            name: normalized_name(milestone["name"], maximum: 120),
            items: Array(milestone["items"]).map { |item| { name: normalized_name(item["name"], maximum: 160) } }
          }
        ]
      }
    end
  end
end
