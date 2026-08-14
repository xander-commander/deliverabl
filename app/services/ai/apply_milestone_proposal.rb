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
      @project
    end

    private

    def apply_existing_suggestions
      collection(@proposal[:existing_milestone_suggestions]).first(MAX_GROUPS).each do |suggestion|
        milestone = @project.milestones.find_by(id: suggestion[:milestone_id])
        raise Error, "A selected milestone is not part of this project." unless milestone
        next_position = milestone.milestone_items.maximum(:position).to_i + 1
        collection(suggestion[:items]).first(MAX_ITEMS_PER_GROUP).each_with_index do |item_data, index|
          milestone.milestone_items.create!(name: required_name(item_data[:name], 160, "milestone item name"), position: next_position + index)
        end
      end
    end

    def apply_new_milestones
      next_position = @project.milestones.maximum(:position).to_i + 1
      activate_first_milestone = @project.milestones.current.none?
      collection(@proposal[:new_milestones]).first(MAX_GROUPS).each_with_index do |milestone_data, milestone_index|
        milestone = @project.milestones.create!(
          name: required_name(milestone_data[:name], 120, "milestone name"),
          position: next_position + milestone_index,
          status: activate_first_milestone && milestone_index.zero? ? :current : :upcoming
        )
        collection(milestone_data[:items]).first(MAX_ITEMS_PER_GROUP).each_with_index do |item_data, item_index|
          milestone.milestone_items.create!(name: required_name(item_data[:name], 160, "milestone item name"), position: item_index)
        end
      end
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
