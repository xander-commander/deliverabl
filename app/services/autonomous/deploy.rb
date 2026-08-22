module Autonomous
  # Thin orchestrator: builds the env vars a deployed instance needs (each
  # project's own RAILS_MASTER_KEY, never a shared/durable credential) and either
  # provisions a Deployment for the first time or redeploys an existing one with a
  # freshly published image — never branching on provider/plan itself, only calling
  # through Hosting::Provider. Defaults to Railway, using the PROJECT CREATOR'S OWN
  # connected account (Secrets/RailwayConnection) — never a Deliverabl-owned
  # account/plan — so the customer stays the account and billing holder throughout.
  class Deploy
    class NoConnectedAccountError < StandardError; end

    def self.default_provider_for(build)
      connection = build.project.creator.railway_connections.find_by(revoked_at: nil)
      raise NoConnectedAccountError, "This project's creator has not connected a Railway account." if connection.blank?

      Hosting::Providers::Railway.new(connection: connection)
    end

    def initialize(build:, provider: nil, image_ref: nil)
      @build = build
      @image_ref = image_ref
      @provider = provider || self.class.default_provider_for(build)
    end

    def call
      deployment = @build.deployment || @build.create_deployment!(provider: :railway)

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
      build_environment = @build.build_environment
      result = provider.provision!(
        name: service_name,
        image_ref: @image_ref,
        repo_full_name: build_environment.repo_full_name,
        branch: build_environment.branch,
        env_vars: env_vars,
        pre_deploy_command: "bin/rails db:prepare"
      )
      deployment.update!(
        external_service_id: result.fetch(:external_service_id),
        external_database_id: result[:external_database_id],
        url: result[:url],
        status: :provisioning,
        metadata: deployment.metadata.merge(result[:metadata] || {})
      )
    end

    def redeploy(deployment)
      result = provider.deploy!(deployment.external_service_id, image_ref: @image_ref, metadata: deployment.metadata)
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
