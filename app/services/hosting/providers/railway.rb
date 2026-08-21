module Hosting
  module Providers
    # Concrete Hosting::Provider backed by Railway, authenticated as the connected
    # CUSTOMER (via their own RailwayConnection) — Deliverabl never provisions under
    # its own account. This is the only place that knows Railway's GraphQL shapes;
    # everything above Hosting::Provider stays provider-agnostic.
    #
    # Railway's relational API needs a project id and environment id alongside a
    # service id for most calls, unlike Render's simpler REST API — those are
    # captured once in provision!'s returned metadata and threaded back in by the
    # caller on every later call (see Hosting::Provider's `metadata:` note).
    class Railway
      DB_SERVICE_NAME = "db".freeze
      DB_MOUNT_PATH = "/var/lib/postgresql/data".freeze

      def initialize(connection:, client: ::Railway::ApiClient.new(connection: connection))
        @connection = connection
        @client = client
      end

      def provision!(name:, image_ref:, env_vars:, pre_deploy_command:)
        project = @client.project_create(name: name)
        project_id = project.fetch("id")
        environment_id = @client.default_environment_id(project_id)

        database_url = provision_database!(project_id: project_id, environment_id: environment_id)

        app_service = @client.service_create(project_id: project_id, name: name, image: image_ref)
        app_service_id = app_service.fetch("id")
        @client.set_variables(
          project_id: project_id, environment_id: environment_id, service_id: app_service_id,
          variables: env_vars.merge("DATABASE_URL" => database_url)
        )
        domain = @client.create_public_domain(environment_id: environment_id, service_id: app_service_id)

        {
          external_service_id: app_service_id,
          external_database_id: nil,
          url: domain.present? ? "https://#{domain}" : nil,
          metadata: { "railway_project_id" => project_id, "railway_environment_id" => environment_id }
        }
      rescue ::Railway::ApiClient::Error => error
        raise Hosting::ProvisioningError, error.message
      end

      def deploy!(external_service_id, image_ref:, metadata: {})
        deploy_id = @client.deploy_image(environment_id: environment_id_from(metadata), service_id: external_service_id, image: image_ref)
        { deploy_id: deploy_id, metadata: {} }
      rescue ::Railway::ApiClient::Error => error
        raise Hosting::ProvisioningError, error.message
      end

      def configure!(external_service_id, env_vars:, metadata: {})
        @client.set_variables(
          project_id: project_id_from(metadata), environment_id: environment_id_from(metadata),
          service_id: external_service_id, variables: env_vars
        )
      rescue ::Railway::ApiClient::Error => error
        raise Hosting::ProvisioningError, error.message
      end

      def status(external_service_id, metadata: {})
        raw = @client.latest_deployment_status(
          project_id: project_id_from(metadata), environment_id: environment_id_from(metadata), service_id: external_service_id
        )
        map_status(raw)
      rescue ::Railway::ApiClient::Error => error
        raise Hosting::ProvisioningError, error.message
      end

      # The public domain is captured once at provision! and persisted on
      # Deployment#url by the caller; Railway's API has no simple "look up this
      # service's domain" query distinct from creating one, so this deliberately
      # returns nil and lets the caller fall back to the already-stored URL.
      def url(external_service_id, metadata: {})
        nil
      end

      def destroy!(external_service_id, external_database_id: nil, metadata: {})
        project_id = metadata["railway_project_id"]
        project_id.present? ? @client.project_delete(project_id) : @client.service_delete(external_service_id)
      end

      private

      def provision_database!(project_id:, environment_id:)
        password = SecureRandom.alphanumeric(32)
        db_service = @client.service_create(project_id: project_id, name: DB_SERVICE_NAME, image: "postgres:16")
        @client.volume_create(project_id: project_id, service_id: db_service.fetch("id"), mount_path: DB_MOUNT_PATH)
        @client.set_variables(
          project_id: project_id, environment_id: environment_id, service_id: db_service.fetch("id"),
          variables: { "POSTGRES_USER" => "app", "POSTGRES_PASSWORD" => password, "POSTGRES_DB" => "app" }
        )
        "postgresql://app:#{password}@#{DB_SERVICE_NAME}.railway.internal:5432/app"
      end

      def project_id_from(metadata)
        metadata.fetch("railway_project_id") { raise Hosting::ProvisioningError, "Missing Railway project id for this deployment." }
      end

      def environment_id_from(metadata)
        metadata.fetch("railway_environment_id") { raise Hosting::ProvisioningError, "Missing Railway environment id for this deployment." }
      end

      STATUS_MAP = {
        "SUCCESS" => :live,
        "BUILDING" => :provisioning,
        "DEPLOYING" => :provisioning,
        "INITIALIZING" => :provisioning,
        "QUEUED" => :provisioning,
        "WAITING" => :provisioning,
        "FAILED" => :failed,
        "CRASHED" => :failed,
        "REMOVED" => :failed
      }.freeze

      def map_status(raw_status)
        STATUS_MAP.fetch(raw_status.to_s, :provisioning)
      end
    end
  end
end
