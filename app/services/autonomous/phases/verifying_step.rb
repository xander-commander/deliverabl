module Autonomous
  module Phases
    # Verify instead of trusting completion claims: two-layer check (automated tests
    # + independent OpenAI grading against the real changed files). On failure,
    # repair once and retry — bounded by RETRY_LIMITS["verifying_step"], same as any
    # other phase. Never marks anything complete itself; only a passing verification
    # lets the chain reach saving_step, which does the actual persistence.
    class VerifyingStep
      include ConnectsEnvironment

      def initialize(build, environment_class: Coding::Environments::Codespace, github_client: Github::Client.new)
        @build = build
        @environment_class = environment_class
        @github_client = github_client
      end

      def call
        milestone = @build.current_milestone
        repository = @build.project.github_repository
        return :retry if milestone.blank? || repository.blank? || @build.build_environment.blank?

        environment = connect_environment(repository)
        return :retry unless environment.status == :ready

        workspace = Coding::Workspace.new(environment)
        coding_agent_run = latest_coding_agent_run(milestone)
        verification = Autonomous::VerifyMilestone.new(build: @build, milestone: milestone, workspace: workspace, coding_agent_run: coding_agent_run).call

        return :advance if verification[:passed]

        Autonomous::RepairMilestone.new(
          build: @build, milestone: milestone, workspace: workspace,
          failing_items: verification[:failing_items], automated: verification[:automated]
        ).call
        :retry
      rescue Coding::Error, Ai::Error => error
        Rails.logger.warn(event: "autonomous_build_verifying_step_failed", autonomous_build_id: @build.id, error_class: error.class.name)
        :retry
      end

      private

      def latest_coding_agent_run(milestone)
        @build.build_environment.coding_agent_runs.where(milestone: milestone).order(:created_at).last
      end
    end
  end
end
