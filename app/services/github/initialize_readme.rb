module Github
  class InitializeReadme
    PATH = "README.md"
    COMMIT_MESSAGE = "Initialize project README"

    def initialize(repository:, client: Client.new)
      @repository = repository
      @client = client
    end

    def call
      repository.with_lock do
        repository.reload
        return :not_applicable if mark_not_applicable
        return :complete if repository.readme_ready?

        requirements = repository.project.finalized_generated_requirements
        return :awaiting_requirements unless requirements

        repository.update!(readme_initialization_attempted_at: Time.current, readme_error: nil)
        if remote_readme_present?
          repository.update!(readme_status: :readme_already_present, readme_initialized_at: nil)
          return :complete
        end

        client.create_file(
          repository.github_installation,
          repository.owner,
          repository.name,
          PATH,
          content: Readme.new(project: repository.project, requirements: requirements.download).render,
          message: COMMIT_MESSAGE
        )
        repository.update!(readme_status: :initialized, readme_initialized_at: Time.current, readme_error: nil)
        :initialized
      end
    rescue Github::Client::Error => error
      record_failure(error)
      raise
    rescue StandardError => error
      Rails.error.report(error, handled: true)
      safe_error = Github::Client::Error.new("Deliverabl could not initialize the project README. Please try again.")
      record_failure(safe_error)
      raise safe_error
    end

    private

    attr_reader :repository, :client

    def mark_not_applicable
      return false unless repository.selected?

      repository.update!(readme_status: :not_applicable, readme_error: nil) unless repository.readme_status_not_applicable?
      true
    end

    def remote_readme_present?
      client.repository_file(repository.github_installation, repository.owner, repository.name, PATH)
      true
    rescue Github::Client::NotFound
      false
    end

    def record_failure(error)
      return unless repository.persisted?

      repository.update_columns(
        readme_status: GithubRepository.readme_statuses.fetch("initialization_failed"),
        readme_error: error.message.to_s.first(500),
        readme_initialization_attempted_at: Time.current,
        updated_at: Time.current
      )
    rescue ActiveRecord::ActiveRecordError
      nil
    end
  end
end
