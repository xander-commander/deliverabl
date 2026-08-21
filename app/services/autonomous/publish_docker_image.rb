module Autonomous
  # Builds the app's Docker image inside the already-connected isolated build
  # environment (it has the verified, already-pushed working tree checked out) and
  # pushes it to a registry Deliverabl itself owns — never a customer credential,
  # never the Deliverabl host. This is what lets Autonomous::Deploy hand Render a
  # plain image reference instead of requiring Render's GitHub App to be authorized
  # on every customer's own repo. Relies entirely on Coding::Environment#run_command;
  # no new environment interface method needed.
  class PublishDockerImage
    def initialize(project:, workspace:, config: Rails.application.config.x.container_registry)
      @project = project
      @workspace = workspace
      @config = config
    end

    def call
      ensure_configured!
      revision = workspace.run_command("git rev-parse --short HEAD").stdout.strip
      image_ref = "#{config.host}/#{config.namespace}/deliverabl-project-#{project.id}:#{revision}"

      workspace.run_command(<<~SHELL.squish)
        echo #{shell_quote(config.token)} | docker login #{shell_quote(config.host)} -u #{shell_quote(config.username)} --password-stdin &&
        docker build -t #{shell_quote(image_ref)} . &&
        docker push #{shell_quote(image_ref)}
      SHELL

      image_ref
    end

    private

    attr_reader :project, :workspace, :config

    def ensure_configured!
      return if [ config.host, config.namespace, config.username, config.token ].all?(&:present?)

      raise Hosting::ConfigurationError, "Container registry is not configured (host/namespace/username/token)."
    end

    def shell_quote(value)
      Shellwords.escape(value.to_s)
    end
  end
end
