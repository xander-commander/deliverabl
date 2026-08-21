module Autonomous
  module Phases
    # Shared by Building/VerifyingStep/SavingStep: reconnect to this build's
    # already-provisioned environment rather than creating a new one.
    module ConnectsEnvironment
      def connect_environment(repository)
        environment = @environment_class.new(
          installation: repository.github_installation,
          owner: repository.owner,
          repo: repository.name,
          github_client: @github_client
        )
        environment.connect!(@build.build_environment.external_id)
        environment
      end
    end
  end
end
