module Autonomous
  # Gathers the structural evidence (routes + file listing) Ai::VerifyRequirementsCoverage
  # judges from, by reconnecting to this build's own environment — never a fresh
  # clone, never trusting the coding agent's own completion claims.
  class VerifyRequirementsCoverage
    include Phases::ConnectsEnvironment

    def initialize(build:, environment_class: Coding::Environments::Codespace, github_client: Github::Client.new, ai_client: Rails.application.config.x.ai.client_factory.call)
      @build = build
      @environment_class = environment_class
      @github_client = github_client
      @ai_client = ai_client
    end

    def call
      project = @build.project
      requirements = project.finalized_generated_requirements
      return { passed: false, findings: [ finding("requirements_missing", "No finalized requirements were found to check coverage against.") ] } unless requirements

      repository = project.github_repository
      return unavailable("No GitHub repository connected.") if repository.blank? || @build.build_environment.blank?

      environment = connect_environment(repository)
      return unavailable("The build environment is not currently reachable.") unless environment.status == :ready

      workspace = Coding::Workspace.new(environment)
      data = Ai::VerifyRequirementsCoverage.new(
        project: project, user: project.creator, requirements_text: requirements.download,
        routes_text: safe_read(workspace, "config/routes.rb"),
        file_listing: workspace.run_command("find app -type f | head -300").stdout,
        client: @ai_client
      ).call

      results = data["results"]
      unsatisfied = results.reject { |result| result["satisfied"] }
      passed = results.any? && unsatisfied.empty?
      { passed: passed, findings: unsatisfied.map { |result| finding("requirement_not_confirmed", "#{result['capability']}: #{result['reasoning']}") } }
    rescue Coding::Error, Ai::Error => error
      unavailable(error.message)
    end

    private

    def safe_read(workspace, path)
      workspace.read_file(path)
    rescue Coding::CommandFailedError
      ""
    end

    def unavailable(detail)
      { passed: false, findings: [ finding("requirements_coverage_unavailable", detail) ] }
    end

    def finding(type, detail)
      { "type" => type, "detail" => detail }
    end
  end
end
