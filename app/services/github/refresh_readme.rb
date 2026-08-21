module Github
  # Overwrites README.md with fresh content once real work exists to describe —
  # distinct from InitializeReadme, which only ever writes the file once and
  # deliberately backs off if a README already exists (the starter template's own
  # README lands during Phase 3 seeding, so InitializeReadme always finds one
  # present here and would otherwise never touch it again). Reuses the existing
  # Github::Readme renderer unchanged.
  class RefreshReadme
    PATH = "README.md"
    COMMIT_MESSAGE = "Deliverabl: refresh README"

    def initialize(repository:, client: Client.new)
      @repository = repository
      @client = client
    end

    def call
      requirements = repository.project.finalized_generated_requirements
      return :awaiting_requirements unless requirements

      content = Readme.new(project: repository.project, requirements: requirements.download).render
      client.create_file(
        repository.github_installation,
        repository.owner,
        repository.name,
        PATH,
        content: content,
        message: COMMIT_MESSAGE,
        sha: current_sha
      )
      :refreshed
    end

    private

    attr_reader :repository, :client

    def current_sha
      client.repository_file(repository.github_installation, repository.owner, repository.name, PATH)["sha"]
    rescue Github::Client::NotFound
      nil
    end
  end
end
