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
      Rails.logger.warn({ event: "ai.pdf_text_extraction", success: false, error_class: error.class.name, document_bytes: @blob.byte_size }.to_json)
      Result.new(text: nil, cache_hit: false)
    end

    private

    def extract_text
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
  end
end
