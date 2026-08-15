require "pdf-reader"

module Ai
  class ExtractDocumentText
    CACHE_VERSION = 1
    CACHE_VERSION_KEY = "deliverabl_ai_text_version"
    CACHE_TEXT_KEY = "deliverabl_ai_text"
    MAX_CHARACTERS = GenerateProjectPlan::MAX_CONTEXT_LENGTH

    Result = Data.define(:text, :cache_hit)

    def initialize(blob)
      @blob = blob
    end

    def call
      metadata = @blob.metadata
      if metadata[CACHE_VERSION_KEY] == CACHE_VERSION && metadata.key?(CACHE_TEXT_KEY)
        return Result.new(text: metadata[CACHE_TEXT_KEY].presence, cache_hit: true)
      end

      text = extract_text
      @blob.update!(metadata: metadata.merge(CACHE_VERSION_KEY => CACHE_VERSION, CACHE_TEXT_KEY => text.to_s))
      Result.new(text: text, cache_hit: false)
    rescue StandardError => error
      Rails.logger.warn({ event: "ai.document_text_extraction", success: false, error_class: error.class.name, document_bytes: @blob.byte_size }.to_json)
      Result.new(text: nil, cache_hit: false)
    end

    private

    def extract_text
      return extract_csv_text if csv?

      text = +""
      @blob.open do |file|
        PDF::Reader.new(file.path).pages.each do |page|
          remaining = MAX_CHARACTERS - text.length
          break unless remaining.positive?

          text << page.text.to_s.first(remaining)
          text << "\n" if text.length < MAX_CHARACTERS
        end
      end
      text.encode("UTF-8", invalid: :replace, undef: :replace).strip.presence
    end

    def extract_csv_text
      source = @blob.download.encode("UTF-8", invalid: :replace, undef: :replace).delete_prefix("\uFEFF")
      parse_csv_rows(source).filter_map do |row|
        values = row.map { |value| value.to_s.strip }
        values.join(" | ") if values.any?(&:present?)
      end.join("\n").first(MAX_CHARACTERS).strip.presence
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
  end
end
