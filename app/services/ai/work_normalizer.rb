module Ai
  module WorkNormalizer
    STOP_WORDS = %w[a an and for from in into of on the to with add allow build create implement make provide set show support].to_set.freeze

    module_function

    def tokens(value)
      value.to_s.downcase.gsub(/[^a-z0-9]+/, " ").split.filter_map do |token|
        next if STOP_WORDS.include?(token)

        token = token.sub(/ies\z/, "y").sub(/(ing|ed|es)\z/, "").sub(/s\z/, "")
        token if token.length > 1
      end.uniq
    end

    def similar?(left, right, threshold: 0.5)
      left_tokens = tokens(left)
      right_tokens = tokens(right)
      return false if left_tokens.empty? || right_tokens.empty?
      return left_tokens == right_tokens if left_tokens.one? || right_tokens.one?

      intersection = (left_tokens & right_tokens).length
      containment = intersection.to_f / [ left_tokens.length, right_tokens.length ].min
      containment >= threshold && intersection >= 2
    end

    def source_key(reference)
      reference = reference.with_indifferent_access
      [ reference[:document_id], reference[:row_number] ].join(":") if reference[:document_id].present? && reference[:row_number].present?
    end
  end
end
