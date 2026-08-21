module Autonomous
  module Phases
    # Requirements generation/decision-resolution intelligence is unchanged and still
    # lives entirely in the existing project_requirements flow (Ai::GenerateRequirements,
    # Ai::FinalizeRequirements). This phase does not re-run or duplicate that — it only
    # confirms a finalized requirements document already exists before the pipeline
    # proceeds to planning. If one doesn't exist yet, the build waits (not a failure).
    class GenerateRequirements
      def initialize(build)
        @build = build
      end

      def call
        @build.project.has_requirements? ? :advance : :pause
      end
    end
  end
end
