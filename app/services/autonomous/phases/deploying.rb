module Autonomous
  module Phases
    # GitHub remains the source of truth and Codespaces remains the isolated
    # build/test environment — this phase does not touch app code. It only: builds
    # a Docker image from the already-verified, already-pushed working tree
    # (Autonomous::PublishDockerImage), hands that image to the project creator's
    # own connected Railway account (Autonomous::Deploy — provider-agnostic in
    # principle, but Railway is the only provider built so far, and it always runs
    # under the CUSTOMER's account/plan, never Deliverabl's), polls until the
    # provider reports the service live, then confirms the deployed URL actually
    # responds before advancing. A live-but-unhealthy deploy, or a status the
    # provider itself reports as failed, never advances — final QA (Phase 9) still
    # runs against the real deployed URL from here, not a locally-run copy.
    class Deploying
      include ConnectsEnvironment

      def initialize(build, environment_class: Coding::Environments::Codespace, github_client: Github::Client.new, provider: nil)
        @build = build
        @environment_class = environment_class
        @github_client = github_client
        @provider = provider
      end

      def call
        repository = @build.project.github_repository
        return :retry if repository.blank? || @build.build_environment.blank?

        deployment = @build.deployment
        return poll_status(deployment) if deployment&.external_service_id.present?

        environment = connect_environment(repository)
        return :retry unless environment.status == :ready

        provider = @provider || Autonomous::Deploy.default_provider_for(@build)
        image_ref = build_image(environment, provider)
        Autonomous::Deploy.new(build: @build, image_ref: image_ref, provider: provider).call
        :wait
      rescue Coding::Error, Hosting::Error, Autonomous::Deploy::NoConnectedAccountError => error
        Rails.logger.warn(event: "autonomous_build_deploying_failed", autonomous_build_id: @build.id, error_class: error.class.name)
        :retry
      end

      private

      # Railway deploys straight from the customer's own GitHub repo (see
      # Hosting::Providers::Railway) and redeploys itself on every merge to the
      # tracked branch — building and pushing a Docker image for it would be
      # pure waste. Only a provider without that git integration (Render, kept
      # only as a fallback) still needs one built here.
      def build_image(environment, provider)
        return nil if provider.is_a?(Hosting::Providers::Railway)

        workspace = Coding::Workspace.new(environment)
        Autonomous::PublishDockerImage.new(project: @build.project, workspace: workspace).call
      end

      def poll_status(deployment)
        provider = @provider || Autonomous::Deploy.default_provider_for(@build)
        case provider.status(deployment.external_service_id, metadata: deployment.metadata)
        when :live
          deployment.update!(status: :live, url: provider.url(deployment.external_service_id, metadata: deployment.metadata) || deployment.url)
          check_health(deployment)
        when :failed
          deployment.update!(status: :failed)
          :retry
        else
          :wait
        end
      rescue Hosting::Error, Autonomous::Deploy::NoConnectedAccountError => error
        Rails.logger.warn(event: "autonomous_build_deploying_status_failed", autonomous_build_id: @build.id, error_class: error.class.name)
        :wait
      end

      def check_health(deployment)
        return :retry if deployment.url.blank?
        return :retry unless Autonomous::VerifyDeploymentHealth.new(url: deployment.url).call

        deployment.update!(health_checked_at: Time.current)
        @build.update!(deploy_url: deployment.url, deployed_at: Time.current, deployment_health_checked_at: Time.current)
        :advance
      end
    end
  end
end
