module Autonomous
  module Phases
    # Phase 4 scope: build and push exactly one milestone, then stop. Pushing to a
    # branch other than the repo's default — rather than straight to the default
    # branch — is the supervised-rollout gate for this phase: nothing lands on the
    # customer's default branch without a human reviewing/merging it. Full
    # multi-milestone automation (and verification before commit) is later phases.
    class Building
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

        push_branch = "deliverabl/build-#{@build.id}"
        token = @github_client.scoped_installation_token(repository.github_installation)
        environment.commit_and_push!(message: "Deliverabl: #{milestone.name}", installation_token: token, branch: push_branch)

        @build.update!(metadata: @build.metadata.merge("last_built_milestone_id" => milestone.id, "review_branch" => push_branch))
        :pause
      rescue Coding::Error => error
        Rails.logger.warn(event: "autonomous_build_building_failed", autonomous_build_id: @build.id, error_class: error.class.name)
        :retry
      end

      private

      def target_milestone
        @build.project.milestones.where.not(status: :completed).order(:position, :created_at).first
      end

      def connect_environment(repository)
        environment = @environment_class.new(
          installation: repository.github_installation,
          owner: repository.owner,
          repo: repository.name,
          github_client: @github_client
        )
        environment.connect!(@build.build_environment.external_id)
        environment
      end
    end
  end
end
