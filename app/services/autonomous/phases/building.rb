module Autonomous
  module Phases
    # Runs Claude against exactly one milestone. Deliberately does not commit, push,
    # or mark anything complete — those only happen after verifying_step confirms the
    # work is real (see Autonomous::Phases::VerifyingStep/SavingStep). Advancing here
    # sets AutonomousBuild#current_milestone so later phases know which milestone
    # they're finishing.
    class Building
      include ConnectsEnvironment

      def initialize(build, environment_class: Coding::Environments::Codespace, github_client: Github::Client.new)
        @build = build
        @environment_class = environment_class
        @github_client = github_client
      end

      def call
        repository = @build.project.github_repository
        return :retry if repository.blank? || @build.build_environment.blank?

        milestone = target_milestone
        return :advance if milestone.blank?

        environment = connect_environment(repository)
        return :retry unless environment.status == :ready

        workspace = Coding::Workspace.new(environment)
        Autonomous::BuildMilestone.new(build: @build, milestone: milestone, workspace: workspace).call

        @build.update!(current_milestone: milestone)
        :advance
      rescue Coding::Error => error
        Rails.logger.warn(event: "autonomous_build_building_failed", autonomous_build_id: @build.id, error_class: error.class.name)
        :retry
      end

      private

      def target_milestone
        @build.project.milestones.where.not(status: :completed).order(:position, :created_at).first
      end
    end
  end
end
