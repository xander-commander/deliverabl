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
        # Applying AI planning changes project work, not project identity. The
        # suggested title remains review-only until a user explicitly renames it.
        ApplyMilestoneProposal.new(
          project: @project,
          proposal: { existing_milestone_suggestions: [], new_milestones: milestones }
        ).call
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
