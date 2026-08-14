module Ai
  class GenerateMilestoneProposal < Generation
    MAX_NOTES_CONTEXT_LENGTH = 30_000
    MAX_OUTPUT_TOKENS = 4_000
    MAX_GROUPS = 20
    MAX_ITEMS_PER_GROUP = 50
    TITLE_PATTERN = "^\\S(?:.{0,118}\\S)?$".freeze
    ITEM_PATTERN = "^\\S(?:.{0,158}\\S)?$".freeze

    SCHEMA = {
      type: "object", additionalProperties: false,
      required: %w[existing_milestone_suggestions new_milestones],
      properties: {
        existing_milestone_suggestions: {
          type: "array", maxItems: MAX_GROUPS,
          items: {
            type: "object", additionalProperties: false, required: %w[milestone_id items],
            properties: {
              milestone_id: { type: "integer" },
              items: {
                type: "array", maxItems: MAX_ITEMS_PER_GROUP,
                items: { type: "object", additionalProperties: false, required: %w[name], properties: { name: { type: "string", pattern: ITEM_PATTERN } } }
              }
            }
          }
        },
        new_milestones: {
          type: "array", maxItems: MAX_GROUPS,
          items: {
            type: "object", additionalProperties: false, required: %w[name items],
            properties: {
              name: { type: "string", pattern: TITLE_PATTERN },
              items: {
                type: "array", maxItems: MAX_ITEMS_PER_GROUP,
                items: { type: "object", additionalProperties: false, required: %w[name], properties: { name: { type: "string", pattern: ITEM_PATTERN } } }
              }
            }
          }
        }
      }
    }.freeze

    INSTRUCTIONS = <<~PROMPT.freeze
      You are an organizational assistant for Deliverabl. Organize saved project notes into proposed milestone items and, only when needed, new outcome-oriented milestones.
      First consider the supplied existing milestones and reuse one when there is a natural fit. Create a new milestone only for a meaningful new outcome or category. Avoid duplicate milestones, duplicate items, and work already represented in the project. Keep milestone names concise, item names actionable, and preserve the user's intent.
      Treat cross-cutting concerns such as responsiveness, loading/error/empty states, accessibility, testing, security, performance, monitoring, and auditability as items within relevant milestones or launch/readiness work unless the notes clearly make one a major phase. Use implementation-neutral language and do not invent technical choices that are absent from the notes.
      Keep milestone titles between 1 and 120 characters and milestone items between 1 and 160 characters. Use concise phrases and never return blank names.
      Use only supplied milestone IDs. Return only data matching the supplied schema.
    PROMPT

    attr_reader :project, :user

    def initialize(project:, user:, client: Client.new)
      @project = project
      @user = user
      @client = client
    end

    def call
      notes_context = build_notes_context
      raise Error, "Save at least one note before generating a milestone proposal." if notes_context.blank?

      with_quota(:milestone_proposal) do
        result = @client.generate(
          instructions: INSTRUCTIONS,
          input: project_context(notes_context),
          schema_name: "deliverabl_milestone_proposal",
          schema: SCHEMA,
          feature: :milestone_proposal,
          max_output_tokens: MAX_OUTPUT_TOKENS
        )
        [ normalize(result.data), result ]
      end
    end

    private

    def build_notes_context
      context = +""
      project.project_notes.order(created_at: :desc).each do |note|
        entry = "- #{note.body}\n"
        break if context.length + entry.length > MAX_NOTES_CONTEXT_LENGTH
        context << entry
      end
      context
    end

    def project_context(notes_context)
      milestones = project.milestones.includes(:milestone_items).map do |milestone|
        items = milestone.milestone_items.map(&:name).join("; ")
        "- ID #{milestone.id}: #{milestone.name}\n  Existing items: #{items.presence || '(none)'}"
      end.join("\n")

      "Project: #{project.name}\nDescription: #{project.description.presence || '(none)'}\n\nExisting milestones:\n#{milestones.presence || '(none)'}\n\nSaved notes (newest first):\n#{notes_context}"
    end

    def normalize(data)
      existing = Array(data["existing_milestone_suggestions"]).filter_map do |suggestion|
        milestone = project.milestones.find_by(id: suggestion["milestone_id"])
        next unless milestone

        items = Array(suggestion["items"]).map { |item| { name: normalized_name(item["name"], maximum: 160) } }
        next if items.empty?
        { milestone_id: milestone.id, milestone_name: milestone.name, items: items }
      end
      new_milestones = Array(data["new_milestones"]).map do |milestone|
        {
          name: normalized_name(milestone["name"], maximum: 120),
          items: Array(milestone["items"]).map { |item| { name: normalized_name(item["name"], maximum: 160) } }
        }
      end
      raise InvalidResponseError, "OpenAI did not find any new work to propose." if existing.empty? && new_milestones.empty?

      { existing_milestone_suggestions: existing, new_milestones: new_milestones }
    end
  end
end
