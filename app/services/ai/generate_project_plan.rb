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
                  type: "object", additionalProperties: false, required: %w[name source_item_ids],
                  properties: {
                    name: { type: "string", pattern: ITEM_PATTERN },
                    source_item_ids: { type: "array", maxItems: 50, items: { type: "integer", minimum: 1 } }
                  }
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

      CSV rows are supplied as numbered CSV SOURCE ITEM records. Preserve each row's source_item_id on the milestone item that represents it. Do not combine completed and unfinished CSV rows into one milestone item. A source status of Done, Complete, Completed, or Closed is completed work; do not infer completion from ambiguous statuses. Existing project structure is authoritative: do not propose work that is already represented there.

      Images are visual planning sources. When images are the only selected sources, convert concrete visible screens, controls, states, content structures, and workflows into conservative planned milestones and items. When text or structured sources are also selected, use images to support and clarify that scope. Do not invent hidden backend behavior, integrations, security rules, or unrelated functionality that the images do not support.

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
      raise Error, "Add project context or select at least one uploaded source before generating a plan." if @requirements.blank? && @documents.empty?
      raise Error, "Requirements must be #{MAX_CONTEXT_LENGTH.to_fs(:delimited)} characters or fewer." if @requirements.length > MAX_CONTEXT_LENGTH

      text_documents = @documents.reject { |source| image?(source) }
      @document_results = text_documents.to_h { |selected_document| [ selected_document, ExtractDocumentText.new(selected_document.blob).call ] }
      @document_texts = @document_results.transform_values(&:text)
      @source_items = build_source_items
      extracted_text_characters = @document_texts.values.compact.sum(&:length)
      document_bytes = @documents.sum { |selected_document| selected_document.blob.byte_size }
      raise Error, "The selected sources must total 50 MB or less." if document_bytes > MAX_DOCUMENT_BYTES
      document_bytes_metric = document_bytes.positive? ? document_bytes : nil
      extracted_text_metric = extracted_text_characters.positive? ? extracted_text_characters : nil
      if @requirements.length + extracted_text_characters > MAX_CONTEXT_LENGTH
        raise Error, "The selected project context is too long. Select fewer sources and try again."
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
      existing = project.milestones.includes(:milestone_items).map do |milestone|
        items = milestone.milestone_items.map { |item| "- #{item.name} (#{item.completed? ? 'completed' : 'unfinished'})" }.join("\n")
        "#{milestone.name} (#{milestone.status})\n#{items}"
      end.join("\n\n")
      text += "\n\nExisting project structure (do not duplicate):\n#{existing}" if existing.present?
      text += "\n\nUser context:\n#{@requirements}" if @requirements.present?
      extracted = @document_texts.filter_map do |selected_document, document_text|
        "Source: #{selected_document.filename}\n#{document_text}" if document_text.present?
      end
      unextracted = @document_texts.filter_map { |selected_document, document_text| selected_document if document_text.blank? }
      images = @documents.select { |source| image?(source) }
      text += "\n\nSelected source text:\n#{extracted.join("\n\n")}" if extracted.any?
      if @source_items.any?
        source_context = @source_items.map do |item|
          "CSV SOURCE ITEM #{item[:id]} | file: #{item[:filename]} | row: #{item[:row_number]} | item: #{item[:item]} | imported status: #{item[:imported_status].presence || '(none)'} | completed: #{item[:completed]}"
        end.join("\n")
        text += "\n\nStructured CSV source items:\n#{source_context}"
      end
      return text if unextracted.empty? && images.empty?

      [
        {
          role: "user",
          content: [
            *images.map { |source| {
              type: "input_image",
              image_url: "data:#{source.blob.content_type};base64,#{Base64.strict_encode64(source.download)}",
              detail: "high"
            } },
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
      raise InvalidResponseError, "Deliverabl did not suggest any milestones. Add more detail and try again." if milestones.empty?

      plan = {
        project_title: data["project_title"].present? ? normalized_name(data["project_title"], maximum: 120) : project.name,
        milestones: milestones.map do |milestone|
          normalized_milestone = {
            name: normalized_name(milestone["name"], maximum: 120),
            items: Array(milestone["items"]).flat_map { |item| normalize_items(item, milestone["name"]) }
          }
          normalized_milestone.merge(change_kind: classify_milestone(normalized_milestone))
        end
      }
      reconciled = ReconcileMilestoneProposal.new(
        project: project,
        proposal: { existing_milestone_suggestions: [], new_milestones: plan[:milestones] }
      ).call
      plan.merge(milestones: reconciled[:new_milestones])
    end

    def build_source_items
      next_id = 0
      @document_results.flat_map do |document, result|
        Array(result.source_items).map do |item|
          next_id += 1
          item.symbolize_keys.merge(id: next_id, document_id: document.id, filename: document.filename.to_s)
        end
      end
    end

    def normalize_items(item, milestone_name)
      name = normalized_name(item["name"], maximum: 160)
      requested_ids = Array(item["source_item_ids"]).select { |id| id.is_a?(Integer) }
      sources = @source_items.select do |source|
        requested_ids.include?(source[:id]) && source_matches_name?(source, name)
      end
      if sources.empty?
        sources = @source_items.select do |source|
          source_matches_name?(source, name)
        end
      end
      return [ { name: name, completed: false, source_references: [] } ] if sources.empty?

      sources.map do |source|
        reference = {
          document_id: source[:document_id], filename: source[:filename], row_number: source[:row_number],
          source_issue_key: source[:source_issue_key],
          source_item: source[:item], imported_status: source[:imported_status], completed: source[:completed],
          reason: "Included from the CSV and grouped under #{milestone_name.to_s.squish}"
        }
        {
          name: sources.one? ? name : normalized_name(source[:item], maximum: 160),
          completed: source[:completed],
          source_references: [ reference ]
        }
      end
    end

    def source_matches_name?(source, name)
      score = source_match_score(name, source)
      scores = @source_items.map { |candidate| [ candidate, source_match_score(name, candidate) ] }
      best_score = scores.map(&:last).max.to_f
      winners = scores.select { |_candidate, candidate_score| candidate_score == best_score }
      score >= 0.5 && winners.one? && winners.sole.first[:id] == source[:id]
    end

    def source_match_score(name, source)
      [ Ai::WorkNormalizer.similarity_score(name, source[:item]),
        Ai::WorkNormalizer.similarity_score(name, source[:description]) ].max
    end

    def image?(source)
      Project::MATERIAL_IMAGE_TYPES.include?(source.blob.content_type)
    end

    def classify_milestone(milestone)
      existing_milestone = project.milestones.detect { |existing| WorkNormalizer.similar?(existing.name, milestone[:name], threshold: 0.6) }
      return "Merged" if existing_milestone

      existing_items = project.milestones.includes(:milestone_items).flat_map(&:milestone_items)
      return "Existing" if milestone[:items].any? && milestone[:items].all? { |item| existing_items.any? { |existing| WorkNormalizer.similar?(existing.name, item[:name], threshold: 0.65) } }

      "New"
    end
  end
end
