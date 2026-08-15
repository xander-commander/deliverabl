module Ai
  class GenerateProjectPlan < Generation
    require "base64"
    MAX_CONTEXT_LENGTH = 20_000
    MAX_DOCUMENT_BYTES = 50.megabytes
    MAX_OUTPUT_TOKENS = 4_000
    MAX_MILESTONES = 20
    MAX_ITEMS_PER_MILESTONE = 50
    TITLE_PATTERN = "^\\S(?:.{0,118}\\S)?$".freeze
    ITEM_PATTERN = "^\\S(?:.{0,158}\\S)?$".freeze

    SCHEMA = {
      type: "object",
      additionalProperties: false,
      required: %w[project_title milestones],
      properties: {
        project_title: {
          anyOf: [
            { type: "string", pattern: TITLE_PATTERN },
            { type: "null" }
          ]
        },
        milestones: {
          type: "array", maxItems: MAX_MILESTONES,
          items: {
            type: "object", additionalProperties: false, required: %w[name items],
            properties: {
              name: { type: "string", pattern: TITLE_PATTERN },
              items: {
                type: "array", maxItems: MAX_ITEMS_PER_MILESTONE,
                items: {
                  type: "object", additionalProperties: false, required: %w[name],
                  properties: { name: { type: "string", pattern: ITEM_PATTERN } }
                }
              }
            }
          }
        }
      }
    }.freeze

    INSTRUCTIONS = <<~PROMPT.freeze
      You are an organizational assistant for Deliverabl. Turn the user's rough requirements, brief, lists, or notes into a practical Project → Milestones → Milestone Items plan.

      Create a concise, outcome-oriented plan that preserves the user's intent and supplied scope. For a typical medium-sized project, aim for 5–8 meaningful milestones, adapting the count when the actual project is materially smaller or larger. Do not pad the plan or force it into a standard template.

      Each milestone should represent a meaningful product capability, substantial outcome, delivery checkpoint, or major phase. Group related requirements into cohesive milestones instead of mirroring every requirements section or turning every task into a milestone. Avoid narrow, arbitrary, duplicate, or generic engineering-discipline milestones.

      Keep milestone items actionable and specific. For a typical medium-sized project, prefer roughly 3–6 meaningful items per milestone, adapting when the source scope calls for fewer or more. Use implementation-neutral language unless the user explicitly supplied a technical choice. Do not invent frameworks, libraries, branching strategies, CI/CD environments, hosting infrastructure, database architecture, deployment topology, monitoring vendors, or other implementation details.

      Treat responsiveness, loading states, empty states, error states, accessibility, testing, security, performance, monitoring, and auditability as cross-cutting concerns. Usually incorporate them into the relevant capability milestones or, when appropriate, a final launch/readiness milestone. Create a standalone milestone for one of these concerns only when the supplied requirements make it a genuine major phase of work.

      Keep the project title and each milestone title between 1 and 120 characters. Keep each milestone item between 1 and 160 characters. Use concise phrases and never return blank names.

      Return only data matching the supplied schema.
    PROMPT

    attr_reader :project, :user

    def initialize(project:, user:, requirements:, documents: nil, document: nil, client: nil)
      @project = project
      @user = user
      @requirements = requirements.to_s.strip
      @documents = Array(documents.presence || document).compact
      @client = client || Client.new(model: Rails.application.config.x.ai.project_plan_model)
    end

    def call
      raise Error, "Add requirements or select at least one uploaded document before generating a plan." if @requirements.blank? && @documents.empty?
      raise Error, "Requirements must be #{MAX_CONTEXT_LENGTH.to_fs(:delimited)} characters or fewer." if @requirements.length > MAX_CONTEXT_LENGTH

      @document_texts = @documents.to_h { |selected_document| [ selected_document, ExtractDocumentText.new(selected_document.blob).call.text ] }
      extracted_text_characters = @document_texts.values.compact.sum(&:length)
      document_bytes = @documents.sum { |selected_document| selected_document.blob.byte_size }
      raise Error, "The selected documents must total 50 MB or less." if document_bytes > MAX_DOCUMENT_BYTES
      document_bytes_metric = document_bytes.positive? ? document_bytes : nil
      extracted_text_metric = extracted_text_characters.positive? ? extracted_text_characters : nil
      if @requirements.length + extracted_text_characters > MAX_CONTEXT_LENGTH
        raise Error, "The selected requirements and documents are too long. Select fewer documents and try again."
      end
      with_quota(
        :project_plan,
        document_bytes: document_bytes_metric,
        extracted_text_characters: extracted_text_metric,
        source_document_ids: @documents.map(&:id)
      ) do
        result = @client.generate(
          instructions: INSTRUCTIONS,
          input: generation_input,
          schema_name: "deliverabl_project_plan",
          schema: SCHEMA,
          feature: :project_plan,
          max_output_tokens: MAX_OUTPUT_TOKENS,
          document_bytes: document_bytes_metric,
          extracted_text_characters: extracted_text_metric
        )
        [ normalize(result.data), result ]
      end
    end

    private

    def generation_input
      text = "Current project name: #{project.name}"
      text += "\n\nUser context:\n#{@requirements}" if @requirements.present?
      extracted = @document_texts.filter_map do |selected_document, document_text|
        "Document: #{selected_document.filename}\n#{document_text}" if document_text.present?
      end
      unextracted = @document_texts.filter_map { |selected_document, document_text| selected_document if document_text.blank? }
      text += "\n\nRequirements document text:\n#{extracted.join("\n\n")}" if extracted.any?
      return text if unextracted.empty?

      [
        {
          role: "user",
          content: [
            *unextracted.map { |selected_document| {
              type: "input_file",
              filename: selected_document.filename.to_s,
              file_data: "data:#{selected_document.blob.content_type};base64,#{Base64.strict_encode64(selected_document.download)}"
            } },
            { type: "input_text", text: text }
          ]
        }
      ]
    end

    def normalize(data)
      milestones = Array(data["milestones"])
      raise InvalidResponseError, "OpenAI did not suggest any milestones. Add more detail and try again." if milestones.empty?

      {
        project_title: data["project_title"].present? ? normalized_name(data["project_title"], maximum: 120) : project.name,
        milestones: milestones.map do |milestone|
          {
            name: normalized_name(milestone["name"], maximum: 120),
            items: Array(milestone["items"]).map { |item| { name: normalized_name(item["name"], maximum: 160) } }
          }
        end
      }
    end
  end
end
