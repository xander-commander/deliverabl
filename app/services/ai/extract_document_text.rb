require "pdf-reader"

module Ai
  class ExtractDocumentText
    CACHE_VERSION = 4
    CACHE_VERSION_KEY = "deliverabl_ai_text_version"
    CACHE_TEXT_KEY = "deliverabl_ai_text"
    CACHE_SOURCE_ITEMS_KEY = "deliverabl_ai_source_items"
    MAX_CHARACTERS = GenerateProjectPlan::MAX_CONTEXT_LENGTH
    COMPLETED_STATUSES = %w[done complete completed closed].freeze

    Result = Data.define(:text, :cache_hit, :source_items)

    def initialize(blob)
      @blob = blob
    end

    def call
      metadata = @blob.metadata
      if metadata[CACHE_VERSION_KEY] == CACHE_VERSION && metadata.key?(CACHE_TEXT_KEY)
        return Result.new(text: metadata[CACHE_TEXT_KEY].presence, cache_hit: true, source_items: Array(metadata[CACHE_SOURCE_ITEMS_KEY]))
      end

      text, source_items = extract_content
      @blob.update!(metadata: metadata.merge(CACHE_VERSION_KEY => CACHE_VERSION, CACHE_TEXT_KEY => text.to_s, CACHE_SOURCE_ITEMS_KEY => source_items))
      Result.new(text: text, cache_hit: false, source_items: source_items)
    rescue StandardError => error
      Rails.logger.warn({ event: "ai.document_text_extraction", success: false, error_class: error.class.name, document_bytes: @blob.byte_size }.to_json)
      Result.new(text: nil, cache_hit: false, source_items: [])
    end

    private

    def extract_content
      return extract_csv_content if csv?
      return [ @blob.download.encode("UTF-8", invalid: :replace, undef: :replace).first(MAX_CHARACTERS).strip.presence, [] ] if generated_requirements?

      text = +""
      @blob.open do |file|
        PDF::Reader.new(file.path).pages.each do |page|
          remaining = MAX_CHARACTERS - text.length
          break unless remaining.positive?

          text << page.text.to_s.first(remaining)
          text << "\n" if text.length < MAX_CHARACTERS
        end
      end
      [ text.encode("UTF-8", invalid: :replace, undef: :replace).strip.presence, [] ]
    end

    def extract_csv_content
      source = @blob.download.encode("UTF-8", invalid: :replace, undef: :replace).delete_prefix("\uFEFF")
      rows = parse_csv_rows(source)
      text = rows.filter_map do |row|
        values = row.map { |value| value.to_s.strip }
        values.join(" | ") if values.any?(&:present?)
      end.join("\n").first(MAX_CHARACTERS).strip.presence
      [ text, csv_source_items(rows) ]
    end

    def csv_source_items(rows)
      headers = Array(rows.first).map { |value| value.to_s.strip }
      normalized_headers = headers.map { |header| header.downcase.gsub(/[^a-z0-9]+/, "_").delete_suffix("_") }
      status_index = normalized_headers.index("status")
      item_index = %w[summary name title task item].filter_map { |name| normalized_headers.index(name) }.first || 0
      description_index = normalized_headers.index("description")
      issue_key_index = %w[issue_key issue_id key id ticket_key].filter_map { |name| normalized_headers.index(name) }.first
      item_type_index = %w[issue_type work_item_type item_type record_type type].filter_map { |name| normalized_headers.index(name) }.first
      priority_index = normalized_headers.index("priority")
      parent_key_index = %w[parent_key parent_id parent].filter_map { |name| normalized_headers.index(name) }.first
      parent_item_index = %w[parent_summary parent_name parent_title parent_item].filter_map { |name| normalized_headers.index(name) }.first
      label_indexes = normalized_headers.each_index.select { |index| normalized_headers[index].in?(%w[label labels tag tags]) }

      items = Array(rows.drop(1)).each_with_index.filter_map do |row, index|
        item = row[item_index].to_s.strip
        next if item.blank?

        imported_status = status_index ? row[status_index].to_s.strip.presence : nil
        normalized_status = imported_status.to_s.downcase.gsub(/[^a-z]+/, " ").squish
        {
          "row_number" => index + 2,
          "item" => item,
          "description" => description_index ? row[description_index].to_s.strip.presence : nil,
          "source_issue_key" => issue_key_index ? row[issue_key_index].to_s.strip.presence : nil,
          "item_type" => item_type_index ? row[item_type_index].to_s.strip.presence : nil,
          "imported_status" => imported_status,
          "priority" => priority_index ? row[priority_index].to_s.strip.presence : nil,
          "labels" => label_indexes.filter_map { |label_index| row[label_index].to_s.strip.presence }.uniq,
          "parent_key" => parent_key_index ? row[parent_key_index].to_s.strip.presence : nil,
          "parent_item" => parent_item_index ? row[parent_item_index].to_s.strip.presence : nil,
          "completed" => COMPLETED_STATUSES.include?(normalized_status)
        }
      end

      referenced_parent_keys = items.filter_map { |item| item["parent_key"].to_s.downcase.presence }.to_set
      items.each do |item|
        item["container"] = referenced_parent_keys.include?(item["source_issue_key"].to_s.downcase)
      end
      items
    end

    def parse_csv_rows(source)
      rows = []
      row = []
      field = +""
      quoted = false
      index = 0

      while index < source.length
        character = source[index]
        if quoted
          if character == '"'
            if source[index + 1] == '"'
              field << '"'
              index += 1
            else
              quoted = false
            end
          else
            field << character
          end
        else
          case character
          when '"'
            field.empty? ? quoted = true : field << character
          when ","
            row << field
            field = +""
          when "\n", "\r"
            row << field
            rows << row
            row = []
            field = +""
            index += 1 if character == "\r" && source[index + 1] == "\n"
          else
            field << character
          end
        end
        index += 1
      end

      rows << (row << field) if row.any? || field.present?
      rows
    end

    def csv?
      Project::MATERIAL_CSV_TYPES.include?(@blob.content_type) || @blob.filename.extension_without_delimiter.to_s.casecmp?("csv")
    end

    def generated_requirements?
      Project::GENERATED_REQUIREMENTS_TYPES.include?(@blob.content_type)
    end
  end
end
