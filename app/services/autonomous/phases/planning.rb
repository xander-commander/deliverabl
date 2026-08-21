module Autonomous
  module Phases
    # Roadmap generation intelligence is unchanged: this only sequences the existing
    # Ai::StartProjectPlanGeneration -> GenerateProjectPlanJob -> Ai::ApplyProjectPlan
    # path (the same one project_plans_controller drives manually) and polls the
    # resulting AiGeneration the same way the existing roadmap-status UI already does.
    #
    # Per the supervised rollout, this phase intentionally stops once milestones are
    # applied rather than auto-advancing to building — Autonomous::Phases::Planning
    # only gets replaced with auto-advance once the isolated coding environment exists.
    class Planning
      def initialize(build)
        @build = build
      end

      def call
        project = @build.project
        return :advance if @build.metadata["planning_applied"]

        generation = current_generation(project) || start_generation!(project)
        return :wait if generation.pending?
        if generation.failed?
          @build.update!(project_plan_generation_id: nil)
          return :retry
        end

        apply!(generation)
        :pause
      rescue Ai::Error => error
        Rails.logger.warn(event: "autonomous_build_planning_failed", autonomous_build_id: @build.id, error_class: error.class.name)
        :retry
      end

      private

      def current_generation(project)
        return @build.project_plan_generation if @build.project_plan_generation_id.present?

        project.ai_generations.pending.project_plan.order(generated_at: :desc).first
      end

      def start_generation!(project)
        generation = Ai::StartProjectPlanGeneration.new(
          project: project,
          user: project.creator,
          requirements: requirements_text,
          documents: project.persisted_resource_attachments.select { |attachment| Project.supported_planning_source?(attachment) },
          notes: project.project_notes.to_a
        ).call
        @build.update!(project_plan_generation_id: generation.id)
        generation
      end

      def apply!(generation)
        Ai::ApplyProjectPlan.new(project: @build.project, plan: generation.result_payload.deep_symbolize_keys).call
        generation.update!(applied_at: Time.current)
        @build.update!(metadata: @build.metadata.merge("planning_applied" => true))
      end

      def requirements_text
        project = @build.project
        [
          "Project: #{project.name}",
          ("Project description: #{project.description}" if project.description.present?),
          "Project type: #{project.project_kind_label}",
          @build.benchmark_brief&.to_prompt_fragment
        ].compact_blank.join("\n\n")
      end
    end
  end
end
