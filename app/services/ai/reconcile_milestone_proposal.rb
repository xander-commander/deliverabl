module Ai
  class ReconcileMilestoneProposal
    ITEM_OPERATIONS = %w[New Existing Updated Merged].freeze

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
      end
    end

    def annotate_new_groups
      collection(@proposal[:new_milestones]).each do |group|
        milestone = matching_milestone(group)
        collection(group[:items]).each { |item| annotate_item(item, milestone) }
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
      incoming_items = collection(group[:items])

      # A semantic milestone-name match is safe only when the incoming work is
      # unsourced, or when a child has deterministic identity in that milestone.
      @milestones.find do |milestone|
        next false unless WorkNormalizer.similar?(milestone.name, name, threshold: 0.75)

        incoming_items.empty? || incoming_items.all? { |item| source_keys(item).empty? } ||
          incoming_items.any? { |item| deterministic_item_match(item, milestone.milestone_items) }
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
      incoming_keys = source_keys(item)
      candidates = preferred_milestone ? preferred_milestone.milestone_items.to_a : @items
      name = item[:name].to_s

      candidates.find do |candidate|
        existing_keys = WorkNormalizer.source_keys(candidate.source_references)
        # Known, distinct provenance is a hard boundary. Semantic similarity is
        # only a fallback when at least one side has no stable identity.
        next false if incoming_keys.any? && existing_keys.any?

        threshold = incoming_keys.empty? && existing_keys.empty? ? 0.65 : 0.8
        WorkNormalizer.similar?(candidate.name, name, threshold: threshold)
      end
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
