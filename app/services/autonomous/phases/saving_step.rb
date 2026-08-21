module Autonomous
  module Phases
    # Only reached once verifying_step has actually confirmed the milestone's
    # remaining items pass both verification layers. Persists completion through the
    # existing MilestoneItem update path (so the existing tracker just reflects
    # reality), commits and pushes — to a review branch, not the repo's default
    # branch, the supervised-rollout gate carried over from Phase 4 — then pauses.
    class SavingStep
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

        push_branch = "deliverabl/build-#{@build.id}"
        token = @github_client.scoped_installation_token(repository.github_installation)
        environment.commit_and_push!(message: "Deliverabl: #{milestone.name}", installation_token: token, branch: push_branch)

        mark_items_complete!(milestone)

        @build.update!(metadata: @build.metadata.merge("review_branch" => push_branch, "last_built_milestone_id" => milestone.id))
        :pause
      rescue Coding::Error => error
        Rails.logger.warn(event: "autonomous_build_saving_step_failed", autonomous_build_id: @build.id, error_class: error.class.name)
        :retry
      end

      private

      def mark_items_complete!(milestone)
        milestone.milestone_items.where(completed: false).find_each { |item| item.update!(completed: true) }
      end
    end
  end
end
