module Ai
  module WorkNormalizer
    STOP_WORDS = %w[a an and for from in into of on the to up with add allow build create implement make provide set show support].to_set.freeze
    TOKEN_ALIASES = {
      "failed" => "fail", "failure" => "fail", "invitations" => "invite", "invitation" => "invite",
      "inviting" => "invite", "messaging" => "message", "teammate" => "member", "teammates" => "member"
    }.freeze

    module_function

    def tokens(value)
      value.to_s.downcase.gsub(/[^a-z0-9]+/, " ").split.filter_map do |token|
        next if STOP_WORDS.include?(token)

        token = TOKEN_ALIASES.fetch(token, token)
        token = token.sub(/ies\z/, "y").sub(/(ing|ed|es)\z/, "").sub(/s\z/, "")
        token if token.length > 1
      end.uniq
    end

    def similar?(left, right, threshold: 0.5)
      similarity_score(left, right) >= threshold
    end

    def similarity_score(left, right)
      left_tokens = tokens(left)
      right_tokens = tokens(right)
      return 0.0 if left_tokens.empty? || right_tokens.empty?
      return left_tokens == right_tokens ? 1.0 : 0.0 if left_tokens.one? || right_tokens.one?

      intersection = (left_tokens & right_tokens).length
      containment = intersection.to_f / [ left_tokens.length, right_tokens.length ].min
      intersection >= 2 ? containment : 0.0
    end

    def source_key(reference)
      reference = reference.with_indifferent_access
      return "issue:#{reference[:source_issue_key].to_s.downcase}" if reference[:source_issue_key].present?
      if reference[:filename].present? && reference[:row_number].present?
        return "file-row:#{reference[:filename].to_s.downcase}:#{reference[:row_number]}"
      end
      "document-row:#{reference[:document_id]}:#{reference[:row_number]}" if reference[:document_id].present? && reference[:row_number].present?
    end

    def source_keys(references)
      Array(references).filter_map { |reference| source_key(reference) }.uniq
    end
  end
end
