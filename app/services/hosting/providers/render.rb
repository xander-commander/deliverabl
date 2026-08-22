module Hosting
  module Providers
    # Concrete Hosting::Provider backed by Render. This is the ONLY place that
    # knows Render's API shapes or plan/region names — everything above
    # Hosting::Provider stays provider-agnostic. Provisions a Postgres database
    # alongside the web service; Render is the only provider evaluated so far where
    # that happens automatically as part of "provision," not a separate interface
    # method, since that's specific to how Render models hosting.
    class Render
      def initialize(client: ::Render::Client.new, config: Rails.application.config.x.render)
        @client = client
        @config = config
      end

      def provision!(name:, image_ref:, env_vars:, pre_deploy_command:, **)
        postgres = @client.create_postgres(name: "#{name}-db", plan: config.default_db_plan, region: config.default_region)
        connection_info = @client.postgres_connection_info(postgres.fetch("id"))
        service = @client.create_image_service(
          name: name, image_path: image_ref, plan: config.default_plan, region: config.default_region,
          pre_deploy_command: pre_deploy_command,
          env_vars: env_vars.merge("DATABASE_URL" => connection_info.fetch("externalConnectionString"))
        )
        {
          external_service_id: service.fetch("service", service).fetch("id"),
          external_database_id: postgres.fetch("id"),
          url: service.dig("serviceDetails", "url") || service.dig("service", "serviceDetails", "url"),
          metadata: { "render_plan" => config.default_plan, "render_region" => config.default_region }
        }
      rescue ::Render::Client::Error => error
        raise Hosting::ProvisioningError, error.message
      end

      def deploy!(external_service_id, metadata: {}, image_ref:, **)
        deploy = @client.create_deploy(external_service_id, image_url: image_ref)
        { deploy_id: deploy.fetch("id"), metadata: { "last_deploy_status" => deploy["status"] } }
      rescue ::Render::Client::Error => error
        raise Hosting::ProvisioningError, error.message
      end

      def configure!(external_service_id, env_vars:, metadata: {})
        @client.update_env_vars(external_service_id, env_vars: env_vars)
      rescue ::Render::Client::Error => error
        raise Hosting::ProvisioningError, error.message
      end

      def status(external_service_id, metadata: {})
        service = @client.service(external_service_id)
        map_status(service.dig("serviceDetails", "deployStatus") || service["status"])
      rescue ::Render::Client::Error => error
        raise Hosting::ProvisioningError, error.message
      end

      def url(external_service_id, metadata: {})
        @client.service(external_service_id).dig("serviceDetails", "url")
      rescue ::Render::Client::Error => error
        raise Hosting::ProvisioningError, error.message
      end

      def destroy!(external_service_id, external_database_id: nil, metadata: {})
        @client.delete_service(external_service_id) if external_service_id.present?
        @client.delete_postgres(external_database_id) if external_database_id.present?
      rescue ::Render::Client::NotFound
        nil
      end

      private

      attr_reader :config

      STATUS_MAP = {
        "live" => :live,
        "build_in_progress" => :provisioning,
        "update_in_progress" => :provisioning,
        "queued" => :provisioning,
        "created" => :provisioning,
        "build_failed" => :failed,
        "update_failed" => :failed,
        "deactivated" => :failed,
        "canceled" => :failed
      }.freeze

      def map_status(raw_status)
        STATUS_MAP.fetch(raw_status.to_s, :provisioning)
      end
    end
  end
end
