module Autonomous
  module Phases
    # GitHub remains the source of truth and Codespaces remains the isolated
    # build/test environment — this phase does not touch app code. It only: builds
    # a Docker image from the already-verified, already-pushed working tree
    # (Autonomous::PublishDockerImage), hands that image to whatever
    # Hosting::Provider is configured (Autonomous::Deploy — provider-agnostic;
    # today that's Render, on a supervised-rollout test plan, but nothing here
    # knows that), polls until the provider reports the service live, then confirms
    # the deployed URL actually responds before advancing. A live-but-unhealthy
    # deploy, or a status the provider itself reports as failed, never advances —
    # final QA (Phase 9) still runs against the real deployed URL from here, not a
    # locally-run copy.
    class Deploying
      include ConnectsEnvironment

      def initialize(build, environment_class: Coding::Environments::Codespace, github_client: Github::Client.new, provider: Rails.application.config.x.render.provider_factory.call)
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

        workspace = Coding::Workspace.new(environment)
        image_ref = Autonomous::PublishDockerImage.new(project: @build.project, workspace: workspace).call
        Autonomous::Deploy.new(build: @build, image_ref: image_ref, provider: @provider).call
        :wait
      rescue Coding::Error, Hosting::Error => error
        Rails.logger.warn(event: "autonomous_build_deploying_failed", autonomous_build_id: @build.id, error_class: error.class.name)
        :retry
      end

      private

      def poll_status(deployment)
        case @provider.status(deployment.external_service_id)
        when :live
          deployment.update!(status: :live, url: @provider.url(deployment.external_service_id) || deployment.url)
          check_health(deployment)
        when :failed
          deployment.update!(status: :failed)
          :retry
        else
          :wait
        end
      rescue Hosting::Error => error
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
