module Autonomous
  module Phases
    # Rewrites README.md to describe the application now that it's actually been
    # built, replacing the starter template's placeholder README. Uses the existing
    # Github::Readme renderer unchanged and commits directly via the Contents API —
    # no coding-agent loop, no isolated environment involved, since this is a single
    # documentation file with no app-behavior risk. Marketing-visual sync (screenshots
    # of the real app) is deferred: there's no deployed URL to capture yet at this
    # point in the lifecycle (deploying comes after this phase).
    class RefreshingProductPresentation
      def initialize(build, github_client: Github::Client.new)
        @build = build
        @github_client = github_client
      end

      def call
        repository = @build.project.github_repository
        return :retry if repository.blank?

        result = Github::RefreshReadme.new(repository: repository, client: @github_client).call
        return :retry if result == :awaiting_requirements

        @build.update!(metadata: @build.metadata.merge("readme_refreshed_at" => Time.current))
        :advance
      rescue Github::Client::Error => error
        Rails.logger.warn(event: "autonomous_build_refreshing_product_presentation_failed", autonomous_build_id: @build.id, error_class: error.class.name)
        :retry
      end
    end
  end
end
