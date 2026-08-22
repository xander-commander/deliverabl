module Ai
  # Summarizes a customer's fix/test/design/feature request into plain-language
  # work the customer can review, plus the concrete pieces that will be built —
  # before any $10 charge, matching the required "show what will be performed"
  # approval step. See ChangeRequestsController and Purchases::ChargeStep.
  class ScopeChangeRequest < Generation
    MAX_CONTEXT_LENGTH = 20_000
    MAX_OUTPUT_TOKENS = 1_000
    MAX_ITEMS = 10
    SUMMARY_PATTERN = "^\\S(?:.{0,238}\\S)?$".freeze

    SCHEMA = {
      type: "object", additionalProperties: false, required: %w[summary item_names],
      properties: {
        summary: { type: "string", pattern: SUMMARY_PATTERN },
        item_names: {
          type: "array", minItems: 1, maxItems: MAX_ITEMS,
          items: { type: "string", pattern: GenerateProjectPlan::ITEM_PATTERN }
        }
      }
    }.freeze

    INSTRUCTIONS = <<~PROMPT.freeze
      #{PlanningContract::CORE}

      A customer submitted a request for a change to their already-built application. Write one or two plain-language sentences a non-technical founder could read, describing exactly what work will be performed. Then list the concrete, independently completable pieces of work needed to deliver it, in build order.

      Use only the customer's own request and the existing project context below. Do not invent unrelated work, expand scope beyond what the customer asked for, or add filler. Keep the summary and each item restating the customer's own request clearly, free of implementation detail they would not recognize.

      Keep the summary under 240 characters and each item between 1 and 160 characters. Return only data matching the schema.
    PROMPT

    attr_reader :change_request, :project, :user

    def initialize(change_request:, client: nil)
      @change_request = change_request
      @project = change_request.project
      @user = change_request.user
      @client = client || Client.new
    end

    def call
      with_quota(:change_request_scope) do
        result = @client.generate(
          instructions: INSTRUCTIONS,
          input: context,
          schema_name: "deliverabl_change_request_scope",
          schema: SCHEMA,
          feature: :change_request_scope,
          max_output_tokens: MAX_OUTPUT_TOKENS
        )
        [ normalize(result.data), result ]
      end
    end

    private

    def context
      lines = +"Project: #{project.name}\n\nCustomer request (#{change_request.kind}):\n"
      lines << "What's needed: #{change_request.description}\n"
      lines << "Desired outcome: #{change_request.desired_outcome}\n" if change_request.desired_outcome.present?
      lines << "Preserve or avoid changing: #{change_request.preserve_notes}\n" if change_request.preserve_notes.present?
      lines << "Inspiration: #{change_request.inspiration_reference}\n" if change_request.inspiration_reference.present?
      lines << "\nExisting milestones:\n"
      project.milestones.order(:position).each do |milestone|
        entry = "- #{milestone.name} (#{milestone.status})\n"
        remaining = MAX_CONTEXT_LENGTH - lines.length
        break unless remaining.positive?

        lines << entry.first(remaining)
      end
      lines
    end

    def normalize(data)
      {
        summary: normalized_name(data["summary"], maximum: 240),
        item_names: Array(data["item_names"]).first(MAX_ITEMS).map { |name| normalized_name(name, maximum: 160) }
      }
    end
  end
end
