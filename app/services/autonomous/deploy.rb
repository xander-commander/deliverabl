module Autonomous
  # Thin orchestrator: builds the env vars a deployed instance needs (each
  # project's own RAILS_MASTER_KEY, never a shared/durable credential) and either
  # provisions a Deployment for the first time or redeploys an existing one with a
  # freshly published image — never branching on provider/plan itself, only calling
  # through Hosting::Provider.
  class Deploy
    def initialize(build:, image_ref:, provider: Rails.application.config.x.render.provider_factory.call)
      @build = build
      @image_ref = image_ref
      @provider = provider
    end

    def call
      deployment = @build.deployment || @build.create_deployment!(provider: :render)

      if deployment.external_service_id.blank?
        provision(deployment)
      else
        redeploy(deployment)
      end

      deployment
    end

    private

    attr_reader :provider

    def provision(deployment)
      result = provider.provision!(
        name: service_name,
        image_ref: @image_ref,
        env_vars: env_vars,
        pre_deploy_command: "bin/rails db:prepare"
      )
      deployment.update!(
        external_service_id: result.fetch(:external_service_id),
        external_database_id: result[:external_database_id],
        url: result[:url],
        status: :provisioning,
        plan: Rails.application.config.x.render.default_plan,
        region: Rails.application.config.x.render.default_region,
        metadata: deployment.metadata.merge(result[:metadata] || {})
      )
    end

    def redeploy(deployment)
      result = provider.deploy!(deployment.external_service_id, image_ref: @image_ref)
      deployment.update!(status: :provisioning, metadata: deployment.metadata.merge(result[:metadata] || {}).merge("last_deploy_id" => result[:deploy_id]))
    end

    def env_vars
      { "RAILS_MASTER_KEY" => Secrets::ProjectMasterKey.fetch_or_create!(@build.project), "RAILS_ENV" => "production" }
    end

    def service_name
      "deliverabl-#{@build.project.suggested_repository_name}-#{@build.id}".first(63)
    end
  end
end
