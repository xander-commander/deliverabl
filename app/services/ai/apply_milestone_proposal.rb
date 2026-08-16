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
        prepare_legacy_proposal!
        apply_existing_suggestions
        apply_new_milestones
        normalize_milestone_statuses!
      end
      @project.reload
    end

    private

    def prepare_legacy_proposal!
      items = collection(@proposal[:existing_milestone_suggestions]).flat_map { |group| collection(group[:items]) } +
        collection(@proposal[:new_milestones]).flat_map { |group| collection(group[:items]) }
      return if items.empty? || items.any? { |item| item[:operation].present? }

      @proposal = ReconcileMilestoneProposal.new(project: @project, proposal: @proposal).call
    end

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
        milestone = target_milestone(milestone_data) || deterministic_milestone_for(milestone_data)
        if milestone.nil? && milestone_data[:operation].to_s == "Existing" && items.none? { |item| item[:operation].to_s == "New" }
          milestone = @project.milestones.find_by(id: items.filter_map { |item| item[:target_milestone_id] }.first)
        end
        milestone ||= @project.milestones.create!(
          name: name,
          position: @project.milestones.maximum(:position).to_i + 1,
          status: :upcoming
        )
        items.each { |item| apply_item(item, milestone) }
      end
    end

    def target_milestone(data)
      return unless data[:operation].to_s.in?(%w[Existing Updated Merged])

      return if data[:target_milestone_id].blank? && data[:operation].to_s == "Existing"

      milestone = @project.milestones.find_by(id: data[:target_milestone_id])
      raise Error, "The reviewed milestone reconciliation target no longer exists." unless milestone
      milestone
    end

    def deterministic_milestone_for(data)
      matches = collection(data[:items]).filter_map { |item| deterministic_existing_item(item) }
      return if matches.empty?

      milestone_ids = matches.map(&:milestone_id).uniq
      @project.milestones.find_by(id: milestone_ids.first) if milestone_ids.one?
    end

    def apply_item(item_data, milestone)
      operation = item_data[:operation].presence || "New"
      if operation == "New"
        if (existing = deterministic_existing_item(item_data))
          return update_existing_item(existing, item_data, "Updated")
        end
        return milestone.milestone_items.create!(
          name: required_name(item_data[:name], 160, "milestone item name"),
          position: milestone.milestone_items.maximum(:position).to_i + 1,
          completed: item_completed?(item_data),
          source_references: source_references(item_data)
        )
      end

      existing = MilestoneItem.joins(:milestone).where(milestones: { project_id: @project.id }).find_by(id: item_data[:target_item_id])
      raise Error, "The reviewed deliverable reconciliation target no longer exists." unless existing

      if item_data[:target_milestone_id].to_s == milestone.id.to_s && existing.milestone_id != milestone.id
        existing.update!(milestone: milestone, position: milestone.milestone_items.maximum(:position).to_i + 1)
      end
      update_existing_item(existing, item_data, operation)
    end

    def deterministic_existing_item(item_data)
      keys = WorkNormalizer.source_keys(source_references(item_data))
      return if keys.empty?

      MilestoneItem.joins(:milestone).where(milestones: { project_id: @project.id }).find do |item|
        (keys & WorkNormalizer.source_keys(item.source_references)).any?
      end
    end

    def update_existing_item(existing, item_data, operation)
      incoming = source_references(item_data)
      incoming_keys = WorkNormalizer.source_keys(incoming)
      existing_keys = WorkNormalizer.source_keys(existing.source_references)
      if incoming_keys.any? && existing_keys.any? && (incoming_keys & existing_keys).empty?
        raise Error, "Distinct sourced deliverables cannot be merged. Generate a fresh review."
      end

      preserve_sourced_truth = operation == "Merged" && incoming_keys.empty? && existing_keys.any?
      updates = {}
      updates[:name] = required_name(item_data[:name], 160, "milestone item name") unless preserve_sourced_truth
      if incoming.any?
        retained = Array(existing.source_references).reject { |reference| incoming_keys.include?(WorkNormalizer.source_key(reference)) }
        updates[:source_references] = (retained + incoming).uniq { |reference| WorkNormalizer.source_key(reference) || reference.to_json }
        updates[:completed] = item_completed?(item_data) unless preserve_sourced_truth
      elsif preserve_sourced_truth
        # Unsourced semantic wording never changes sourced completion/provenance.
        updates.delete(:completed)
      end
      existing.update!(updates)
      existing
    end

    def normalize_milestone_statuses!
      milestones = @project.milestones.includes(:milestone_items).order(:position, :created_at).to_a
      current = milestones.find(&:current?)
      unfinished = milestones.select { |milestone| milestone.milestone_items.empty? || milestone.milestone_items.any? { |item| !item.completed? } }
      selected_current = current if current && unfinished.include?(current)
      selected_current ||= unfinished.first
      now = Time.current

      milestones.each do |milestone|
        final_status = if milestone.milestone_items.any? && milestone.milestone_items.all?(&:completed?)
          :completed
        elsif milestone == selected_current
          :current
        else
          :upcoming
        end
        milestone.update_columns(
          status: Milestone.statuses.fetch(final_status.to_s),
          completed_at: (final_status == :completed ? milestone.completed_at || now : nil),
          updated_at: now
        )
      end
    end

    def item_completed?(item_data)
      references = source_references(item_data)
      structured = references.select { |reference| reference["imported_status"].present? || reference["source_kind"] == "structured_work" }
      relevant = structured.presence || references
      relevant.any? && relevant.all? { |reference| ActiveModel::Type::Boolean.new.cast(reference["completed"]) }
    end

    def source_references(item_data)
      value = item_data[:source_references] || item_data[:source_references_json]
      value = JSON.parse(value) if value.is_a?(String) && value.present?
      Array(value).filter_map do |reference|
        next unless reference.respond_to?(:to_h)

        reference.to_h.stringify_keys.slice(
          "document_id", "note_id", "filename", "row_number", "source_issue_key", "source_item",
          "source_kind", "source_evidence_id", "imported_status", "planning_state", "planning_priority",
          "description", "item_type", "priority", "labels", "parent_key", "parent_item", "container",
          "completed", "reason"
        )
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
