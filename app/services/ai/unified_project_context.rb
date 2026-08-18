require "base64"

module Ai
  class UnifiedProjectContext
    SOURCE_ROLES = {
      note: "project evidence; explicit requirements, decisions, deferrals, constraints, and technical choices carry their stated meaning",
      requirements_document: "project evidence extracted from a requirements-labeled resource; the label does not grant greater planning depth or authority",
      context_document: "project evidence extracted from a document; explicit requirements, deferrals, constraints, and technical choices carry their stated meaning",
      structured_work: "structured current work state with durable row identity and status; hierarchy is context, never mandatory roadmap structure",
      image: "visual evidence for confirmed UI and behavior; visible elements are context, not automatic product requirements"
    }.freeze
    MAX_REQUIREMENT_EVIDENCE = 80

    attr_reader :evidence, :document_results, :extracted_text_characters, :document_bytes

    def initialize(notes:, documents:)
      @notes = notes
      @documents = documents
      @evidence = []
      @document_results = {}
      @extracted_text_characters = 0
      @document_bytes = documents.sum { |document| document.blob.byte_size }
      build
    end

    def text
      role_guide = SOURCE_ROLES.map { |kind, role| "#{kind}=#{role}" }.join("; ")
      normalization = "All sources below feed one normalized project understanding. Source type, order, rows, headings, and section boundaries must not determine roadmap structure or depth."
      "#{normalization}\nEvidence role guide: #{role_guide}\n\n#{evidence.map { |source| evidence_text(source) }.join("\n\n")}"
    end

    def provider_input(project_context)
      images = evidence.select { |source| source[:kind] == :image }
      return project_context if images.empty?

      [ {
        role: "user",
        content: [
          *images.map { |source| image_input(source) },
          { type: "input_text", text: project_context }
        ]
      } ]
    end

    def evidence_ids
      evidence.map { |source| source[:id] }
    end

    def source_references(evidence_ids:, work_name:, state:, priority:, milestone_name:)
      selected = evidence.index_by { |source| source[:id] }.values_at(*Array(evidence_ids)).compact
      completed = operationally_completed?(selected, state)

      selected.map do |source|
        base = {
          source_kind: source[:kind].to_s,
          source_evidence_id: source[:id],
          filename: source[:filename],
          source_item: source[:kind] == :structured_work ? source[:item] : work_name,
          description: source[:kind] == :structured_work ? source[:description] : nil,
          planning_state: state,
          planning_priority: priority,
          completed: completed,
          reason: reason_for(source, milestone_name)
        }

        case source[:kind]
        when :note
          base.merge(note_id: source[:note].id)
        when :structured_work
          base.merge(
            document_id: source[:document].id,
            row_number: source[:row_number],
            source_issue_key: source[:source_issue_key],
            imported_status: source[:imported_status],
            item_type: source[:item_type],
            priority: source[:priority],
            labels: Array(source[:labels]),
            parent_key: source[:parent_key],
            parent_item: source[:parent_item],
            container: ActiveModel::Type::Boolean.new.cast(source[:container])
          )
        else
          base.merge(document_id: source[:document].id)
        end
      end
    end

    private

    def build
      next_id = 0
      @notes.each do |note|
        requirement_chunks(note.body, join_wrapped: false).each do |content|
          next_id += 1
          evidence << {
            id: next_id, kind: :note, note: note,
            filename: "Project note · #{note.created_at.to_date.iso8601}", content: content,
            saved_at: note.created_at.iso8601
          }
        end
      end

      @documents.each do |document|
        if image?(document)
          next_id += 1
          evidence << {
            id: next_id, kind: :image, document: document,
            filename: document.filename.to_s, content_type: document.blob.content_type
          }
          next
        end

        result = ExtractDocumentText.new(document.blob).call
        @document_results[document.id] = result
        @extracted_text_characters += result.text.to_s.length
        if result.text.blank?
          raise Error, "We couldn't read text from #{document.filename}. Try a text-based PDF or CSV instead."
        end

        if result.source_items.any?
          result.source_items.each do |item|
            next_id += 1
            evidence << item.symbolize_keys.merge(
              id: next_id, kind: :structured_work, document: document,
              filename: document.filename.to_s
            )
          end
        else
          compact_requirement_chunks(requirement_chunks(result.text)).each_with_index do |content, index|
            next_id += 1
            evidence << {
              id: next_id, kind: Project.requirements_resource?(document) ? :requirements_document : :context_document, document: document,
              filename: document.filename.to_s, content: content, section_number: index + 1
            }
          end
        end
      end
    end

    def evidence_text(source)
      header = "EVIDENCE #{source[:id]} | kind: #{source[:kind]} | source: #{source[:filename]}"
      header += " | role: visual evidence only; do not infer unsupported product capabilities" if source[:kind] == :image && image_only?
      case source[:kind]
      when :note
        "#{header} | saved: #{source[:saved_at]}\n#{source[:content]}"
      when :structured_work
        hierarchy = if ActiveModel::Type::Boolean.new.cast(source[:container])
          "container: true; use as hierarchy/context and do not create a redundant deliverable when child rows represent its work"
        elsif source[:parent_key].present? || source[:parent_item].present?
          "parent: #{source[:parent_item].presence || source[:parent_key]}"
        else
          "parent: (none)"
        end
        fields = [
          "row: #{source[:row_number]}", "item: #{source[:item]}",
          ("type: #{source[:item_type]}" if source[:item_type].present?),
          ("description: #{source[:description]}" if source[:description].present?),
          ("imported status: #{source[:imported_status]}" if source[:imported_status].present?),
          "completed: #{source[:completed]}",
          ("priority: #{source[:priority]}" if source[:priority].present?),
          ("labels: #{Array(source[:labels]).join(', ')}" if Array(source[:labels]).any?),
          hierarchy
        ].compact
        "#{header} | #{fields.join(' | ')}"
      when :image
        if image_only?
          "#{header}\nThe image is attached to this request. Use it to clarify visible UI, navigation, layout, states, and reasonably unambiguous demonstrated behavior. Visible controls, sample content, and mock data are not automatic requirements. Without independent project support, retain them as visual context rather than inferring product capabilities or hidden systems."
        else
          "#{header}\nThe image is attached to this request. Use it as supporting evidence for concepts established by other project sources or the existing roadmap, and merge it with the same underlying outcome. Treat unsupported visible elements and sample content as visual context rather than new scope."
        end
      else
        "#{header} | evidence chunk: #{source[:section_number]}\n#{source[:content]}"
      end
    end

    def requirement_chunks(text, join_wrapped: true)
      paragraphs = markdown_evidence_blocks(text)
      joined = []
      paragraphs.each do |paragraph|
        if join_wrapped && joined.any? && !joined.last.match?(/[.!?:]\z/) && paragraph.match?(/\A[a-z]/)
          joined[-1] = "#{joined.last} #{paragraph}"
        else
          joined << paragraph
        end
      end

      chunks = joined.flat_map { |paragraph| paragraph.split(/(?<=[.!?])\s+(?=[A-Z])/i) }
        .flat_map { |sentence| sentence.split(/\s+and\s+(?=(?:can\b|should\b|must\b|no\b|manage\b|email verification\b|subscription\b|cancellation\b|the application\b|users?\b|workspace\b))/) }
        .map(&:squish).reject(&:blank?)
      chunks.presence || [ text.to_s.squish ]
    end

    def markdown_evidence_blocks(text)
      blocks = []
      buffer = []
      flush = lambda do
        value = buffer.join(" ").squish
        blocks << value if value.present?
        buffer.clear
      end

      text.to_s.each_line do |line|
        value = line.strip
        if value.blank?
          flush.call
        elsif value.match?(/\A[#]{1,6}\s+/) || value.match?(/\A(?:[-*]|\d+[.)])\s+/)
          flush.call
          blocks << value.squish
        else
          buffer << value
        end
      end
      flush.call
      blocks
    end

    def compact_requirement_chunks(chunks)
      return chunks if chunks.length <= MAX_REQUIREMENT_EVIDENCE

      group_size = (chunks.length.to_f / MAX_REQUIREMENT_EVIDENCE).ceil
      chunks.each_slice(group_size).map { |group| group.join(" ") }
    end

    def image_input(source)
      {
        type: "input_image",
        image_url: "data:#{source[:content_type]};base64,#{Base64.strict_encode64(source[:document].download)}",
        detail: "low"
      }
    end

    def image?(document)
      Project::MATERIAL_IMAGE_TYPES.include?(document.blob.content_type)
    end

    def image_only?
      evidence.any? && evidence.all? { |source| source[:kind] == :image }
    end

    def operationally_completed?(sources, state)
      structured = sources.select { |source| source[:kind] == :structured_work && !ActiveModel::Type::Boolean.new.cast(source[:container]) }
      return structured.all? { |source| ActiveModel::Type::Boolean.new.cast(source[:completed]) } if structured.any?

      state.to_s == "completed"
    end

    def reason_for(source, milestone_name)
      case source[:kind]
      when :structured_work
        "Structured work state retained and grouped under #{milestone_name.to_s.squish}"
      when :requirements_document
        "Requirement evidence grouped under #{milestone_name.to_s.squish}"
      when :context_document
        "Project context grouped under #{milestone_name.to_s.squish}"
      when :note
        "Project decision or priority context grouped under #{milestone_name.to_s.squish}"
      when :image
        "Supporting visual evidence for work grouped under #{milestone_name.to_s.squish}"
      end
    end
  end
end
