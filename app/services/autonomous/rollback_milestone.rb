module Autonomous
  # Reverts a project's deployed app back to the state it was in right after
  # a given milestone shipped — force-moving the repo's default branch back to
  # that milestone's recorded commit (Github::Client#update_branch_ref), then
  # nudging the connected Railway service to redeploy that older code. Doesn't
  # touch billing: rolling back is not a refund, just a "I liked it better
  # before" revert.
  class RollbackMilestone
    class NoShippedStateError < StandardError; end

    def initialize(milestone:, github_client: Github::Client.new, provider: nil)
      @milestone = milestone
      @project = milestone.project
      @github_client = github_client
      @provider = provider
    end

    def call
      sha = @milestone.shipped_commit_sha
      raise NoShippedStateError, "This step has no recorded shipped state to roll back to." if sha.blank?

      repository = @project.github_repository
      build = @project.autonomous_build
      build_environment = build&.build_environment
      raise NoShippedStateError, "This project has no connected repository yet." if repository.blank? || build_environment.blank?

      @github_client.update_branch_ref(repository.github_installation, repository.owner, repository.name, branch: build_environment.branch, sha: sha)
      redeploy!(build)
    end

    private

    def redeploy!(build)
      deployment = build&.deployment
      return if deployment&.external_service_id.blank?

      provider = @provider || Autonomous::Deploy.default_provider_for(build)
      provider.deploy!(deployment.external_service_id, metadata: deployment.metadata)
    end
  end
end
