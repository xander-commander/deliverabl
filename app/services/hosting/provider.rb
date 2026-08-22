module Hosting
  # Abstract interface every hosting provider implements. AutonomousBuild and
  # Autonomous::Phases::Deploying only ever call through this — never a
  # provider-specific class or a hardcoded plan/provider name — so production
  # hosting economics (who pays, which provider, customer-owned accounts, a
  # Deliverabl-managed fleet, some mix) can change later without touching the
  # orchestration layer. Mirrors Coding::Environment's role for build environments.
  #
  # `metadata:` carries whatever provider-specific context provision! returned
  # (e.g. Railway's project/environment ids, which its relational GraphQL API
  # needs alongside a service id but Render's simpler REST API never did) —
  # callers always pass back the Deployment's stored metadata verbatim; a
  # provider that doesn't need it just ignores the argument.
  class Provider
    # Creates the hosting resources (app + any backing database) for one build.
    # Providers take whichever of image_ref: (a built Docker image) or
    # repo_full_name:/branch: (the customer's own GitHub repo, for a provider
    # that redeploys itself on push) they actually need and ignore the rest.
    # Returns a Hash: {external_service_id:, external_database_id:, url:, metadata:}.
    def provision!(name:, env_vars:, pre_deploy_command:, image_ref: nil, repo_full_name: nil, branch: nil)
      raise NotImplementedError
    end

    # Deploys a new revision to an already-provisioned service — either a freshly
    # built image, or (for a repo-linked provider) just a nudge to redeploy the
    # latest commit on its tracked branch. Returns a Hash: {deploy_id:, metadata:}.
    def deploy!(external_service_id, metadata: {}, image_ref: nil)
      raise NotImplementedError
    end

    # Updates the running service's environment variables/secrets without a new
    # deploy (e.g. rotating a project secret).
    def configure!(external_service_id, env_vars:, metadata: {})
      raise NotImplementedError
    end

    # :provisioning, :live, or :failed — never invents a status the provider
    # itself hasn't reported.
    def status(external_service_id, metadata: {})
      raise NotImplementedError
    end

    def url(external_service_id, metadata: {})
      raise NotImplementedError
    end

    def destroy!(external_service_id, external_database_id: nil, metadata: {})
      raise NotImplementedError
    end
  end
end
