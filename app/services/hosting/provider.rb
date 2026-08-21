module Hosting
  # Abstract interface every hosting provider implements. AutonomousBuild and
  # Autonomous::Phases::Deploying only ever call through this — never a
  # provider-specific class or a hardcoded plan/provider name — so production
  # hosting economics (who pays, which provider, customer-owned accounts, a
  # Deliverabl-managed fleet, some mix) can change later without touching the
  # orchestration layer. Mirrors Coding::Environment's role for build environments.
  class Provider
    # Creates the hosting resources (app + any backing database) for one build.
    # Returns a Hash: {external_service_id:, external_database_id:, url:, metadata:}.
    def provision!(name:, image_ref:, env_vars:, pre_deploy_command:)
      raise NotImplementedError
    end

    # Deploys a new revision (e.g. a freshly pushed image) to an already-provisioned
    # service. Returns a Hash: {deploy_id:, metadata:}.
    def deploy!(external_service_id, image_ref:)
      raise NotImplementedError
    end

    # Updates the running service's environment variables/secrets without a new
    # deploy (e.g. rotating a project secret).
    def configure!(external_service_id, env_vars:)
      raise NotImplementedError
    end

    # :provisioning, :live, or :failed — never invents a status the provider
    # itself hasn't reported.
    def status(external_service_id)
      raise NotImplementedError
    end

    def url(external_service_id)
      raise NotImplementedError
    end

    def destroy!(external_service_id, external_database_id: nil)
      raise NotImplementedError
    end
  end
end
