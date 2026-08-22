module Autonomous
  module Phases
    # Only reached once verifying_step has actually confirmed the milestone's
    # remaining items pass both verification layers — automated tests and
    # independent QA. Persists completion through the existing MilestoneItem
    # update path (so the existing tracker just reflects reality, and
    # Milestone#synchronize_status_from_items! flips the milestone's own status to
    # completed automatically), commits and pushes to a per-build review branch,
    # then merges that branch into the repo's default branch — this merge is what
    # ships the change: a Railway service linked to this repo redeploys itself as
    # soon as the merge lands. Only verified work ever reaches this phase, so
    # nothing merges to the default branch without having passed both checks
    # first. Then immediately continues: loops back to building the next
    # incomplete milestone, or advances past the milestone loop once none remain.
    # Never pauses on success — only unresolved failures (handled upstream by
    # verifying_step's bounded repair loop) or exhausted retries stop the chain.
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

        # Verification already passed by the time we're here (see class comment)
        # — merging now is what actually ships the change: a Railway service
        # linked to this repo redeploys itself as soon as its tracked branch
        # (the repo's default branch) picks up this merge.
        default_branch = @build.build_environment.branch
        @github_client.merge_branch(repository.github_installation, repository.owner, repository.name, base: default_branch, head: push_branch)
        shipped_sha = @github_client.branch_head_sha(repository.github_installation, repository.owner, repository.name, branch: default_branch)

        mark_items_complete!(milestone)
        milestone.update!(shipped_commit_sha: shipped_sha) if shipped_sha.present?

        @build.update!(metadata: @build.metadata.merge("review_branch" => push_branch, "last_built_milestone_id" => milestone.id))
        next_milestone.present? ? :loop_milestone : :advance
      rescue Coding::Error, Github::Client::Error => error
        Rails.logger.warn(event: "autonomous_build_saving_step_failed", autonomous_build_id: @build.id, error_class: error.class.name)
        :retry
      end

      private

      def mark_items_complete!(milestone)
        milestone.milestone_items.where(completed: false).find_each { |item| item.update!(completed: true) }
      end

      def next_milestone
        @build.project.milestones.where.not(status: :completed).order(:position, :created_at).first
      end
    end
  end
end
