module Ai
  class ApplyProjectPlan
    MAX_MILESTONES = GenerateProjectPlan::MAX_MILESTONES
    MAX_ITEMS_PER_MILESTONE = GenerateProjectPlan::MAX_ITEMS_PER_MILESTONE

    def initialize(project:, plan:)
      @project = project
      @plan = plan
    end

    def call
      milestones = collection(@plan[:milestones]).first(MAX_MILESTONES)
      raise Error, "Keep at least one milestone in your plan." if milestones.empty?

      Project.transaction do
        @project.update!(name: required_name(@plan[:project_title], 120, "project title"))
        next_position = @project.milestones.maximum(:position).to_i + 1
        activate_first_milestone = @project.milestones.current.none?
        milestones.each_with_index do |milestone_data, milestone_index|
          milestone = @project.milestones.create!(
            name: required_name(milestone_data[:name], 120, "milestone name"),
            position: next_position + milestone_index,
            status: activate_first_milestone && milestone_index.zero? ? :current : :upcoming
          )
          collection(milestone_data[:items]).first(MAX_ITEMS_PER_MILESTONE).each_with_index do |item_data, item_index|
            milestone.milestone_items.create!(name: required_name(item_data[:name], 160, "milestone item name"), position: item_index)
          end
        end
      end
      @project
    end

    private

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
