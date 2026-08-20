module Autonomous
  module Phases
    # Placeholder phase handler used by states that don't have real logic wired up yet.
    # Each phase gets replaced with a real handler (Autonomous::Phases::ResearchProductCategory,
    # Autonomous::Phases::GenerateRequirements, etc.) as the corresponding rollout phase lands.
    class NoOpPhase
      def initialize(build)
        @build = build
      end

      def call
        :advance
      end
    end
  end
end
