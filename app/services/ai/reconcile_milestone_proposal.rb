module Ai
  class ReconcileMilestoneProposal
    ITEM_OPERATIONS = %w[New Existing Updated Merged].freeze
    GENERIC_ITEM_TOKENS = %w[
      ability account allow build can capability create creation customer display enable entry feedback implement
      item make manage management member owner people product project provide show support team user view workspace
    ].to_set.freeze
    OUTCOME_STOP_WORDS = %w[
      a an and as at by each for from in into of on or the through to up with
    ].to_set.freeze
    PRESENTATION_TOKENS = %w[
      appearance dashboard header layout place placement position screen surface visual visually
    ].to_set.freeze
    OUTCOME_TOKEN_ALIASES = {
      "creation" => "create", "filtering" => "filter", "management" => "manage"
    }.freeze

    def initialize(project:, proposal:)
      @project = project
      @proposal = proposal.deep_dup
      @milestones = project.milestones.includes(:milestone_items).to_a
      @items = @milestones.flat_map(&:milestone_items)
      @groups_emptied_by_image_filter = Set.new
    end

    def call
      annotate_existing_groups
      annotate_new_groups
      remove_empty_groups!
      @proposal
    end

    private

    def annotate_existing_groups
      collection(@proposal[:existing_milestone_suggestions]).each do |group|
        milestone = @project.milestones.find_by(id: group[:milestone_id])
        next unless milestone

        group[:change_kind] = "Updated"
        collection(group[:items]).each { |item| annotate_item(item, milestone) }
        discard_unsupported_image_items!(group)
        consolidate_targeted_items!(group)
      end
    end

    def annotate_new_groups
      collection(@proposal[:new_milestones]).each do |group|
        milestone = matching_milestone(group)
        collection(group[:items]).each { |item| annotate_item(item, milestone) }
        discard_unsupported_image_items!(group)
        consolidate_targeted_items!(group)
        operations = collection(group[:items]).map { |item| item[:operation] }
        target_ids = collection(group[:items]).filter_map { |item| item[:target_milestone_id] }.uniq
        if operations.any? && operations.none? { |operation| operation == "New" }
          group[:operation] = "Existing"
          group[:target_milestone_id] = target_ids.sole if target_ids.one?
          group[:change_kind] = operations.all? { |operation| operation == "Existing" } ? "Existing" : "Updated"
        elsif milestone.nil?
          group[:operation] = "New"
          group[:target_milestone_id] = nil
          group[:change_kind] = "New"
        else
          group[:operation] = "Updated"
          group[:target_milestone_id] = milestone.id
          group[:change_kind] = "Updated"
        end
        group[:change_kind] ||= if milestone.nil?
          "New"
        elsif operations.all? { |operation| operation == "Existing" }
          "Existing"
        else
          "Updated"
        end
      end
    end

    def matching_milestone(group)
      name = group[:name].to_s
      ranked = @milestones.reject { |milestone| completed_milestone_with_new_work?(milestone, group) }
        .map { |milestone| [ milestone, semantic_rank(milestone.name, name) ] }
        .select { |_milestone, rank| rank.first >= 0.5 }
        .sort_by { |_milestone, rank| [ -rank.first, -rank.second ] }
      return if ranked.empty?
      return if ranked.second && ranked.first.last == ranked.second.last

      ranked.first.first
    end

    def completed_milestone_with_new_work?(milestone, group)
      return false unless milestone.completed?

      collection(group[:items]).any? do |item|
        deterministic_item_match(item, @items)&.milestone_id != milestone.id
      end
    end

    def annotate_item(item, preferred_milestone)
      exact = deterministic_item_match(item, @items)
      match = exact || semantic_item_match(item, preferred_milestone)

      unless match
        item[:operation] = "New"
        return
      end

      item[:target_item_id] = match.id
      item[:target_milestone_id] = match.milestone_id
      item[:merge_target_name] = match.name
      item[:changes] = changes_for(match, item)
      item[:operation] = item[:changes].empty? ? "Existing" : (exact ? "Updated" : "Merged")
    end

    def deterministic_item_match(item, candidates)
      incoming_keys = source_keys(item)
      return if incoming_keys.empty?

      candidates.find do |candidate|
        existing_keys = WorkNormalizer.source_keys(candidate.source_references)
        (incoming_keys & existing_keys).any?
      end
    end

    def semantic_item_match(item, preferred_milestone)
      preferred = preferred_milestone ? preferred_milestone.milestone_items.to_a : @items
      match = best_semantic_item_match(item, preferred, threshold: 0.5)
      return match if match
      return unless preferred_milestone

      best_semantic_item_match(item, @items - preferred, threshold: 0.5)
    end

    def best_semantic_item_match(item, candidates, threshold:)
      incoming_keys = source_keys(item)
      ranked = candidates.filter_map do |candidate|
        existing_keys = WorkNormalizer.source_keys(candidate.source_references)
        # Known, distinct provenance is a hard boundary. Semantic similarity is
        # only a fallback when at least one side has no stable identity.
        next if incoming_keys.any? && existing_keys.any?

        rank = best_semantic_item_rank(candidate, item, threshold: threshold)
        [ candidate, rank ] if rank
      end.sort_by { |_candidate, rank| rank.map { |value| -value } }
      return if ranked.empty?
      return if ranked.second && ranked.first.last == ranked.second.last

      ranked.first.first
    end

    def semantic_item_rank(left, right)
      left_tokens = WorkNormalizer.tokens(left)
      right_tokens = WorkNormalizer.tokens(right)
      intersection = left_tokens & right_tokens
      distinctive = intersection.reject { |token| GENERIC_ITEM_TOKENS.include?(token) }
      union = left_tokens | right_tokens
      minimum = [ left_tokens.length, right_tokens.length ].min
      [
        distinctive.length,
        right_tokens.any? ? distinctive.length.to_f / right_tokens.length : 0.0,
        union.any? ? intersection.length.to_f / union.length : 0.0,
        minimum.positive? ? intersection.length.to_f / minimum : 0.0
      ]
    end

    def qualified_semantic_item_rank?(left, right, rank, threshold:, conservative: false)
      outcome_score = outcome_similarity_score(left, right, symmetric: conservative)
      required_outcome_score = [ threshold, 0.6 ].max
      return false if outcome_score < required_outcome_score
      return true if rank.first >= 2 && WorkNormalizer.similarity_score(left, right) >= threshold
      return true if rank.first == 1 && WorkNormalizer.similarity_score(left, right) >= [ threshold, 0.75 ].max

      minimum = [ WorkNormalizer.tokens(left).length, WorkNormalizer.tokens(right).length ].min
      rank.first == 1 && minimum <= 2 && rank.last >= threshold
    end

    def outcome_similarity_score(left, right, symmetric: false)
      left_tokens = outcome_tokens(left)
      right_tokens = outcome_tokens(right)
      return 0.0 if left_tokens.empty? || right_tokens.empty?

      intersection = (left_tokens & right_tokens).length
      denominator = if symmetric
        (left_tokens | right_tokens).length
      else
        [ left_tokens.length, right_tokens.length ].min
      end
      intersection.to_f / denominator
    end

    def outcome_tokens(value)
      value.to_s.downcase.gsub(/[^a-z0-9]+/, " ").split.filter_map do |token|
        next if OUTCOME_STOP_WORDS.include?(token)

        token = WorkNormalizer::TOKEN_ALIASES.fetch(token, token)
        token = token.sub(/ies\z/, "y").sub(/(ing|ed|es)\z/, "").sub(/s\z/, "")
        token = OUTCOME_TOKEN_ALIASES.fetch(token, token)
        token if token.length > 1
      end.uniq
    end

    def best_semantic_item_rank(candidate, item, threshold:)
      return if validation_work?(candidate.name) != validation_work?(item[:name])

      conservative = image_derived?(item)
      direct = semantic_item_rank(candidate.name, item[:name])
      if qualified_semantic_item_rank?(candidate.name, item[:name], direct, threshold: threshold, conservative: conservative)
        return [ 1, *direct ]
      end

      incoming_texts = references(item).filter_map { |reference| reference.with_indifferent_access[:source_item] }.uniq
      existing_texts = Array(candidate.source_references).filter_map { |reference| reference.with_indifferent_access[:source_item] }.uniq
      ranks = incoming_texts.product(existing_texts).filter_map do |left, right|
        rank = semantic_item_rank(left, right)
        [ 0, *rank ] if qualified_semantic_item_rank?(left, right, rank, threshold: threshold, conservative: conservative)
      end
      ranks.max { |left, right| left <=> right }
    end

    def image_derived?(item)
      item_references = references(item)
      item_references.any? && item_references.any? do |reference|
        reference.with_indifferent_access[:source_kind] == "image"
      end
    end

    def discard_unsupported_image_items!(group)
      had_items = collection(group[:items]).any?
      group[:items] = collection(group[:items]).reject do |item|
        next false unless item[:operation] == "New" && image_derived?(item)
        next false if independently_supported?(item) || roadmap_supports_image_capability?(item)

        preserve_visual_context(item)
        true
      end
      @groups_emptied_by_image_filter << group.object_id if had_items && group[:items].empty?
    end

    def independently_supported?(item)
      references(item).any? do |reference|
        kind = reference.with_indifferent_access[:source_kind]
        kind.present? && kind != "image"
      end
    end

    def roadmap_supports_image_capability?(item)
      incoming = capability_tokens(item[:name])
      return false if incoming.empty?

      @items.any? do |candidate|
        existing = capability_tokens(candidate.name)
        next false if existing.empty?

        intersection = (incoming & existing).length
        union = (incoming | existing).length
        union.positive? && intersection.to_f / union >= 0.6
      end
    end

    def capability_tokens(value)
      outcome_tokens(value).reject { |token| PRESENTATION_TOKENS.include?(token) }
    end

    def preserve_visual_context(item)
      visual_context = collection(@proposal[:visual_context])
      visual_context << { name: item[:name], source_references: references(item) }
      @proposal[:visual_context] = visual_context.uniq do |entry|
        [ entry[:name], references(entry).map { |reference| reference.with_indifferent_access[:source_evidence_id] }.compact.sort ]
      end
    end

    def remove_empty_groups!
      %i[existing_milestone_suggestions new_milestones].each do |key|
        next unless @proposal[key].is_a?(Array)

        @proposal[key].reject! { |group| @groups_emptied_by_image_filter.include?(group.object_id) }
      end
    end

    def validation_work?(name)
      name.to_s.match?(/\b(?:automate(?:d)?|coverage|test(?:ing)?|validat(?:e|ion)|verif(?:y|ication))\b/i)
    end

    def semantic_rank(left, right)
      left_tokens = WorkNormalizer.tokens(left)
      right_tokens = WorkNormalizer.tokens(right)
      intersection = (left_tokens & right_tokens).length
      union = (left_tokens | right_tokens).length
      [ WorkNormalizer.similarity_score(left, right), union.positive? ? intersection.to_f / union : 0.0 ]
    end

    def consolidate_targeted_items!(group)
      consolidated = []
      collection(group[:items]).each do |item|
        target_id = item[:target_item_id].presence
        completed = completed_from(references(item))
        existing = target_id && consolidated.find do |candidate|
          candidate[:target_item_id].to_s == target_id.to_s && completed_from(references(candidate)) == completed
        end
        unless existing
          consolidated << item
          next
        end

        combined = (references(existing) + references(item)).uniq do |reference|
          WorkNormalizer.source_key(reference) || reference.to_json
        end
        existing[:source_references] = combined
        existing.delete(:source_references_json)
        existing[:name] = existing[:merge_target_name].presence || item[:merge_target_name].presence || existing[:name]
        existing[:changes] = (Array(existing[:changes]) + Array(item[:changes]) + [ "source" ]).uniq
        existing[:operation] = "Merged"
      end
      group[:items] = consolidated
    end

    def changes_for(existing, item)
      changes = []
      changes << "name" if existing.name != item[:name].to_s.squish
      incoming = references(item)
      changes << "source" if incoming.any? && incoming != Array(existing.source_references)
      incoming_completed = completed_from(incoming)
      changes << "completion" unless incoming_completed.nil? || incoming_completed == existing.completed?
      changes
    end

    def completed_from(references)
      return if references.empty?

      structured = references.select do |reference|
        source = reference.with_indifferent_access
        source[:imported_status].present? || source[:source_kind] == "structured_work"
      end
      relevant = structured.presence || references
      relevant.all? { |reference| ActiveModel::Type::Boolean.new.cast(reference.with_indifferent_access[:completed]) }
    end

    def source_keys(item)
      WorkNormalizer.source_keys(references(item))
    end

    def references(item)
      value = item[:source_references] || item[:source_references_json]
      value = JSON.parse(value) if value.is_a?(String) && value.present?
      Array(value)
    rescue JSON::ParserError
      []
    end

    def collection(value)
      value.is_a?(Hash) ? value.values : Array(value)
    end
  end
end
