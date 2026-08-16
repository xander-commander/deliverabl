module Ai
  class ReconcileMilestoneProposal
    ITEM_OPERATIONS = %w[New Existing Updated Merged].freeze
    GENERIC_ITEM_TOKENS = %w[
      account can customer entry feedback item member owner people product project team user workspace
    ].to_set.freeze

    def initialize(project:, proposal:)
      @project = project
      @proposal = proposal.deep_dup
      @milestones = project.milestones.includes(:milestone_items).to_a
      @items = @milestones.flat_map(&:milestone_items)
    end

    def call
      annotate_existing_groups
      annotate_new_groups
      @proposal
    end

    private

    def annotate_existing_groups
      collection(@proposal[:existing_milestone_suggestions]).each do |group|
        milestone = @project.milestones.find_by(id: group[:milestone_id])
        next unless milestone

        group[:change_kind] = "Updated"
        collection(group[:items]).each { |item| annotate_item(item, milestone) }
        consolidate_targeted_items!(group)
      end
    end

    def annotate_new_groups
      collection(@proposal[:new_milestones]).each do |group|
        milestone = matching_milestone(group)
        collection(group[:items]).each { |item| annotate_item(item, milestone) }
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

    def qualified_semantic_item_rank?(left, right, rank, threshold:)
      return true if rank.first >= 2
      return true if rank.first == 1 && WorkNormalizer.similarity_score(left, right) >= 0.75

      minimum = [ WorkNormalizer.tokens(left).length, WorkNormalizer.tokens(right).length ].min
      rank.first == 1 && minimum <= 2 && rank.last >= threshold
    end

    def best_semantic_item_rank(candidate, item, threshold:)
      return if validation_work?(candidate.name) != validation_work?(item[:name])

      direct = semantic_item_rank(candidate.name, item[:name])
      if qualified_semantic_item_rank?(candidate.name, item[:name], direct, threshold: threshold)
        return [ 1, *direct ]
      end

      incoming_texts = references(item).filter_map { |reference| reference.with_indifferent_access[:source_item] }.uniq
      existing_texts = Array(candidate.source_references).filter_map { |reference| reference.with_indifferent_access[:source_item] }.uniq
      ranks = incoming_texts.product(existing_texts).filter_map do |left, right|
        rank = semantic_item_rank(left, right)
        [ 0, *rank ] if qualified_semantic_item_rank?(left, right, rank, threshold: threshold)
      end
      ranks.max { |left, right| left <=> right }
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
