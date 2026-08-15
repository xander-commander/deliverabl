module Ai
  class ApplyMilestoneProposal
    MAX_GROUPS = GenerateMilestoneProposal::MAX_GROUPS
    MAX_ITEMS_PER_GROUP = GenerateMilestoneProposal::MAX_ITEMS_PER_GROUP

    def initialize(project:, proposal:)
      @project = project
      @proposal = proposal
    end

    def call
      Project.transaction do
        apply_existing_suggestions
        apply_new_milestones
      end
      @project.reload
    end

    private

    def apply_existing_suggestions
      collection(@proposal[:existing_milestone_suggestions]).first(MAX_GROUPS).each do |suggestion|
        milestone = @project.milestones.find_by(id: suggestion[:milestone_id])
        raise Error, "A selected milestone is not part of this project." unless milestone

        collection(suggestion[:items]).first(MAX_ITEMS_PER_GROUP).each { |item| apply_item(item, milestone) }
      end
    end

    def apply_new_milestones
      collection(@proposal[:new_milestones]).first(MAX_GROUPS).each do |milestone_data|
        name = required_name(milestone_data[:name], 120, "milestone name")
        items = collection(milestone_data[:items]).first(MAX_ITEMS_PER_GROUP)
        matching_milestone = @project.milestones.detect { |milestone| WorkNormalizer.similar?(milestone.name, name, threshold: 0.6) }

        if items.empty?
          create_milestone(name, items) unless matching_milestone
          next
        end

        unmatched = items.reject do |item|
          existing_item = matching_item(item, preferred_milestone: matching_milestone)
          merge_item(existing_item, item) if existing_item
          existing_item.present?
        end
        next if unmatched.empty?

        milestone = matching_milestone || create_milestone(name, unmatched)
        unmatched.each { |item| apply_item(item, milestone) }
      end
    end

    def create_milestone(name, items)
      completed = items.any? && items.all? { |item| item_completed?(item) }
      status = if completed
        :completed
      elsif @project.milestones.current.none?
        :current
      else
        :upcoming
      end
      @project.milestones.create!(name: name, position: @project.milestones.maximum(:position).to_i + 1, status: status)
    end

    def apply_item(item_data, milestone)
      if (existing_item = matching_item(item_data, preferred_milestone: milestone))
        merge_item(existing_item, item_data)
        return existing_item
      end

      completed = item_completed?(item_data)
      if milestone.completed? && !completed
        milestone.update_columns(status: Milestone.statuses.fetch("current"), completed_at: nil, updated_at: Time.current)
      end
      milestone.milestone_items.create!(
        name: required_name(item_data[:name], 160, "milestone item name"),
        position: milestone.milestone_items.maximum(:position).to_i + 1,
        completed: completed,
        source_references: source_references(item_data)
      )
    end

    def matching_item(item_data, preferred_milestone: nil)
      references = source_references(item_data)
      keys = references.filter_map { |reference| WorkNormalizer.source_key(reference) }
      candidates = @project.milestones.includes(:milestone_items).flat_map(&:milestone_items)
      if keys.any?
        sourced = candidates.find do |item|
          existing_keys = Array(item.source_references).filter_map { |reference| WorkNormalizer.source_key(reference) }
          (existing_keys & keys).any?
        end
        return sourced if sourced
      end

      name = required_name(item_data[:name], 160, "milestone item name")
      preferred = preferred_milestone&.milestone_items&.detect { |item| WorkNormalizer.similar?(item.name, name) }
      preferred || candidates.find { |item| WorkNormalizer.similar?(item.name, name, threshold: 0.65) }
    end

    def merge_item(existing_item, item_data)
      incoming = source_references(item_data)
      merged = (Array(existing_item.source_references) + incoming).uniq { |reference| WorkNormalizer.source_key(reference) || reference.to_json }
      updates = {}
      updates[:source_references] = merged if merged != existing_item.source_references
      updates[:completed] = true if item_completed?(item_data) && !existing_item.completed?
      existing_item.update!(updates) if updates.any?
      existing_item
    end

    def item_completed?(item_data)
      references = source_references(item_data)
      references.any? && references.all? { |reference| ActiveModel::Type::Boolean.new.cast(reference["completed"] || reference[:completed]) }
    end

    def source_references(item_data)
      value = item_data[:source_references] || item_data[:source_references_json]
      value = JSON.parse(value) if value.is_a?(String) && value.present?
      Array(value).filter_map do |reference|
        next unless reference.respond_to?(:to_h)

        reference.to_h.stringify_keys.slice("document_id", "filename", "row_number", "source_item", "imported_status", "completed", "reason")
      end
    rescue JSON::ParserError
      []
    end

    def collection(value)
      value.is_a?(Hash) ? value.values : Array(value)
    end

    def required_name(value, maximum, label)
      value = value.to_s.squish
      raise Error, "Every #{label} must have a name." if value.blank?
      raise Error, "Each #{label} must be #{maximum} characters or fewer." if value.length > maximum
      value
    end
  end
end
