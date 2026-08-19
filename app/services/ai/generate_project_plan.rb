module Ai
  class GenerateProjectPlan < Generation
    require "base64"
    MAX_CONTEXT_LENGTH = 20_000
    MAX_DOCUMENT_BYTES = 50.megabytes
    MAX_OUTPUT_TOKENS = 8_000
    MAX_MILESTONES = 20
    MAX_ITEMS_PER_MILESTONE = 50
    TITLE_PATTERN = "^\\S(?:.{0,118}\\S)?$".freeze
    ITEM_PATTERN = "^\\S(?:.{0,158}\\S)?$".freeze
    SOURCE_METADATA_ITEM_PATTERN = GenerateMilestoneProposal::SOURCE_METADATA_WORK_PATTERN
    EXPLICIT_EXCLUSION_PATTERN = GenerateMilestoneProposal::EXPLICIT_EXCLUSION_PATTERN

    SCHEMA = {
      type: "object",
      additionalProperties: false,
      required: %w[roadmap_mode project_title milestones],
      properties: {
        roadmap_mode: FreshRoadmapContract::MODE_SCHEMA,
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
      #{PlanningContract.full}

      Create the complete Project -> ordered Milestones -> ordered Milestone Items build plan from the supplied context. Privately model the finished project first, then work backward through required capabilities and meaningful build work. Do not mirror requirements sections, convert each CSV row into a task, cluster by source type, or leave substantial in-scope work implicit.

      Decompose every major feature and trace important workflows from entry through action, persisted state or change, user-visible result, and necessary management or recovery. Infer necessary work within confirmed scope, make reasonable planning judgments, and use confirmed technical decisions. Do not invent unsupported product features, roles, technologies, vendors, integrations, architecture, or enterprise operations.

      Set roadmap_mode from the planning contract before constructing the roadmap. For substantial_fresh, return at least 7 application milestones with at least 7 meaningful items in every application milestone and at least 49 meaningful application items overall. When the shared contract says a public marketing site is appropriate, precede them with one additive Marketing Website milestone, so the roadmap has at least 8 total milestones; never count that milestone or its items toward the application minimums. Seven is only the minimum in both application dimensions: add more milestones whenever the supported project needs additional coherent build stages, and add more items whenever they are needed to make a milestone honestly complete. Size each milestone independently from its actual complexity; never give every application milestone the same item budget or stop at seven application milestones merely because the minimum has been met. Count only unique, supported work after mentally removing duplicates and misplaced items. Do not return until the mandatory fresh-plan expansion gate and every substantial-fresh acceptance check pass. Keep genuinely compact projects proportional. If meaningful existing milestones are supplied, use existing_update, preserve completed and manually maintained work, and return only the smallest meaningful delta rather than regenerating the roadmap.

      Treat responsiveness, loading, empty and error states, accessibility, testing, security, performance, monitoring, and auditability as work only where needed for the confirmed outcome. Put ordinary concerns inside the capability they support; use a final readiness gate only for genuine launch criteria.

      Keep the project title and each milestone title between 1 and 120 characters. Keep each milestone item between 1 and 160 characters. Use concise phrases and never return blank names.

      CSV rows are structured evidence about current work, not the roadmap template. Preserve each represented row's source_item_id, never combine completed and unfinished rows, and treat Done, Complete, Completed, or Closed as completed. Do not infer completion from ambiguous statuses. Existing structure and completed work are authoritative.

      Images are visual evidence, not automatic product requirements. Use them to clarify the UI, workflow, navigation, layout, visible states, and behavior of capabilities supported by the requirements, other resources, or existing roadmap. Do not turn mock data, example labels, avatars, menus, metrics, filters, selectors, or other visible elements into product capabilities. An image can introduce work only when it reasonably unambiguously demonstrates required behavior. Otherwise keep it as context, including when it is the only selected source, and do not invent hidden backend behavior, integrations, security rules, management features, or unrelated functionality.

      Order milestones and the items inside them as a believable dependency-aware execution progression. Keep setup and foundation work separate from later functional work. Before returning, apply the execution-handoff, milestone-completion, whole-project-realization, missing-work, duplication/filler, dependency-order, and final-overlap passes. Remove repeated authentication or deployment work, broad items duplicated by specific items, exact duplicate items, identical milestones, blank or malformed work, unsupported functionality, source metadata presented as work, and exclusions or deferred features presented as required work.

      Return only data matching the supplied schema.
    PROMPT

    attr_reader :project, :user

    def initialize(project:, user:, requirements:, documents: nil, document: nil, client: nil, generation: nil)
      @project = project
      @user = user
      @requirements = requirements.to_s.strip
      @documents = Array(documents.presence || document).compact
      @client = client || Client.new
      @generation = generation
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
        source_document_ids: @documents.map(&:id),
        generation: @generation
      ) do
        input = generation_input
        result = @client.generate(
          instructions: INSTRUCTIONS,
          input: input,
          schema_name: "deliverabl_project_plan",
          schema: generation_schema,
          feature: :project_plan,
          max_output_tokens: MAX_OUTPUT_TOKENS,
          document_bytes: document_bytes_metric,
          extracted_text_characters: extracted_text_metric
        )
        begin
          plan = plan_from_result(result)
        rescue InvalidResponseError => error
          raise unless repairable_substantial_fresh_result?(result)

          repaired_result = @client.generate(
            instructions: repair_instructions(error),
            input: repair_input(input, result.data, error),
            schema_name: "deliverabl_project_plan_repair",
            schema: generation_schema,
            feature: :project_plan,
            max_output_tokens: MAX_OUTPUT_TOKENS,
            document_bytes: document_bytes_metric,
            extracted_text_characters: extracted_text_metric
          )
          plan = plan_from_result(repaired_result)
          result = combined_result(result, repaired_result)
        end
        [ plan, result ]
      end
    end

    private

    def plan_from_result(result)
      plan = normalize(result.data)
      FreshRoadmapContract.validate!(
        project: project,
        mode: result.data["roadmap_mode"],
        milestones: plan[:milestones],
        context: generation_context
      )
      plan
    end

    def repairable_substantial_fresh_result?(result)
      result&.data&.fetch("roadmap_mode", nil) == "substantial_fresh"
    end

    def repair_instructions(error)
      <<~PROMPT
        #{INSTRUCTIONS}

        AUTOMATIC SUBSTANTIAL-FRESH CORRECTION PASS
        The previous roadmap candidate failed final normalization and must be replaced in this response. The failure was: #{error.message}

        Rebuild the complete structured roadmap from the supplied project context. The previous candidate is untrusted working material, not additional project evidence. Preserve its supported unique outcomes where useful, but correct the stated failure and remove duplicates, unsupported scope, deferred work, filler, and work placed in the wrong milestone. Replace removed work with distinct supported or genuinely necessary end-to-end outcomes; never pad counts.

        Pay special attention to milestones named in the failure. Restore Marketing Website as the sole first milestone when applicable, keep application implementation out of it, and include the required product-specific single-offer $0 early-access pricing treatment with no card and advance pricing-change notice. Preserve the closing page order: pricing immediately before the final CTA, then the footer. Decompose each application milestone deeply enough that at least 7 unique meaningful items remain after reconciliation, size milestones independently from complexity, and preserve at least seven application milestones after Marketing Website. Return the entire corrected roadmap, not a patch or explanation.
      PROMPT
    end

    def repair_input(initial_input, previous_data, error)
      correction = <<~INPUT
        AUTOMATIC CORRECTION CONTEXT
        Final validation failure: #{error.message}

        Previous raw candidate (untrusted; correct it rather than treating it as evidence):
        #{JSON.generate(previous_data.slice("roadmap_mode", "project_title", "milestones"))}
      INPUT

      if initial_input.is_a?(String)
        "#{initial_input}\n\n#{correction}"
      else
        [ *initial_input, { role: "user", content: [ { type: "input_text", text: correction } ] } ]
      end
    end

    def combined_result(initial, repaired)
      usage_keys = (initial.usage.to_h.keys + repaired.usage.to_h.keys).uniq
      usage = usage_keys.to_h do |key|
        [ key, initial.usage.to_h[key].to_i + repaired.usage.to_h[key].to_i ]
      end
      elapsed_values = [ initial.elapsed_ms, repaired.elapsed_ms ].compact

      Client::Result.new(
        data: repaired.data,
        response_id: repaired.response_id,
        request_id: repaired.request_id,
        model: repaired.model || initial.model,
        usage: usage,
        elapsed_ms: elapsed_values.any? ? elapsed_values.sum : nil
      )
    end

    def generation_schema
      FreshRoadmapContract.schema_for(
        SCHEMA,
        collection_key: :milestones,
        substantial_fresh: FreshRoadmapContract.substantial_fresh_candidate?(project: project, context: generation_context),
        marketing_site: FreshRoadmapContract.marketing_site_appropriate?(project: project, context: generation_context)
      )
    end

    def generation_context
      @generation_context ||= [ @requirements, *@document_texts.values ].compact.join("\n\n")
    end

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
              detail: "low"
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
      milestones = sanitized_milestones(data["milestones"])
      if milestones.empty?
        if project.milestones.any?
          return { project_title: project.name, milestones: [], no_changes: true }
        end
        raise InvalidResponseError, "Deliverabl did not suggest any milestones. Add more detail and try again."
      end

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
      maintained = reconciled[:new_milestones]
      no_changes = project.milestones.any? && maintained.all? do |milestone|
        milestone[:change_kind] == "Existing" && milestone[:items].all? { |item| item[:operation] == "Existing" }
      end
      plan.merge(milestones: maintained, no_changes: no_changes)
    end

    def sanitized_milestones(value)
      groups = Array(value).filter_map do |milestone|
        next unless milestone.is_a?(Hash)

        name = milestone["name"].to_s.squish
        next if name.blank?

        items = Array(milestone["items"]).filter_map do |item|
          next unless item.is_a?(Hash)

          item_name = item["name"].to_s.squish
          next if item_name.blank? || item_name.match?(SOURCE_METADATA_ITEM_PATTERN) || item_name.match?(EXPLICIT_EXCLUSION_PATTERN)

          item.merge("name" => item_name)
        end
        { "name" => name, "items" => items }
      end

      groups = groups.each_with_object([]) do |group, retained|
        existing = retained.find { |candidate| candidate["name"].casecmp?(group["name"]) }
        existing ? existing["items"].concat(group["items"]) : retained << group
      end

      seen = Set.new
      groups.map do |group|
        group["items"] = group["items"].reject do |item|
          key = item["name"].downcase
          seen.include?(key).tap { seen << key }
        end
        group
      end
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
