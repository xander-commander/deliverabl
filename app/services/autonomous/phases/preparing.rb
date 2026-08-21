module Autonomous
  module Phases
    # First real phase: provisions this build's own Rails master key (independent of
    # deployment), then provisions the isolated build environment and seeds it with
    # the Rails starter template — all before any requirements/roadmap/coding work
    # begins. Every step here is idempotent so a retried/resumed job just picks up
    # wherever it left off.
    class Preparing
      def initialize(build, environment_class: Coding::Environments::Codespace, github_client: Github::Client.new)
        @build = build
        @environment_class = environment_class
        @github_client = github_client
      end

      def call
        Secrets::ProjectMasterKey.fetch_or_create!(@build.project)

        repository = @build.project.github_repository
        return :retry if repository.blank?

        record = @build.build_environment || provision_environment_record!(repository)
        environment = connect_environment(record, repository)

        case environment.status
        when :provisioning
          record.touch_used!
          return :wait
        when :ready
          record.update!(status: :ready, last_used_at: Time.current) unless record.ready?
        when :failed, :terminated
          record.update!(status: environment.status)
          return :retry
        end

        seed_starter_template!(environment, record, repository) unless @build.metadata["starter_template_seeded"]
        :advance
      rescue Coding::Error => error
        Rails.logger.warn(event: "autonomous_build_preparing_failed", autonomous_build_id: @build.id, error_class: error.class.name)
        :retry
      end

      private

      def provision_environment_record!(repository)
        @build.create_build_environment!(
          provider: :codespace,
          status: :provisioning,
          repo_full_name: "#{repository.owner}/#{repository.name}",
          branch: repository.default_branch.presence || "main",
          last_used_at: Time.current
        )
      end

      def connect_environment(record, repository)
        environment = @environment_class.new(
          installation: repository.github_installation,
          owner: repository.owner,
          repo: repository.name,
          github_client: @github_client
        )
        if record.external_id.present?
          environment.connect!(record.external_id)
        else
          environment.create!(repo_full_name: record.repo_full_name, branch: record.branch)
          record.update!(external_id: environment.codespace_name)
        end
        environment
      end

      def seed_starter_template!(environment, record, repository)
        Autonomous::SeedStarterTemplate.new(environment: environment).call
        token = @github_client.scoped_installation_token(repository.github_installation)
        environment.commit_and_push!(message: "Initial commit from Rails starter template", installation_token: token, branch: record.branch)
        @build.update!(metadata: @build.metadata.merge("starter_template_seeded" => true))
      end
    end
  end
end
