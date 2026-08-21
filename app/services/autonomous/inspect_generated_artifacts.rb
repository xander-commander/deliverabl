module Autonomous
  # "Where applicable" per the plan: most projects don't generate exportable
  # artifacts at all, so this only becomes a real check when the finalized
  # requirements actually describe one (export/download/report generation). When
  # they don't, it passes as not_applicable rather than failing on an
  # irrelevant check. When they do, it's a structural check only — does a
  # plausible export route exist in routes.rb — not a functional test that the
  # artifact actually generates correctly; that needs deeper, not-yet-built
  # tooling (running the export and inspecting the resulting file).
  class InspectGeneratedArtifacts
    include Phases::ConnectsEnvironment

    ARTIFACT_KEYWORDS = /\b(export|download|generate[sd]?\s+(a\s+)?(pdf|csv|report|invoice|receipt)|\.pdf\b|\.csv\b)/i
    ROUTE_KEYWORDS = /export|download|\.pdf|\.csv|report/i

    def initialize(build:, environment_class: Coding::Environments::Codespace, github_client: Github::Client.new)
      @build = build
      @environment_class = environment_class
      @github_client = github_client
    end

    def call
      project = @build.project
      requirements = project.finalized_generated_requirements
      return { passed: true, findings: [], applicable: false } unless requirements
      return { passed: true, findings: [], applicable: false } unless requirements.download.to_s.match?(ARTIFACT_KEYWORDS)

      repository = project.github_repository
      return unavailable("No GitHub repository connected.") if repository.blank? || @build.build_environment.blank?

      environment = connect_environment(repository)
      return unavailable("The build environment is not currently reachable.") unless environment.status == :ready

      routes = Coding::Workspace.new(environment).read_file("config/routes.rb")
      found = routes.to_s.match?(ROUTE_KEYWORDS)
      { passed: found, applicable: true, findings: found ? [] : [ finding("no_export_route_found", "Requirements mention a generated artifact, but no matching route was found in config/routes.rb.") ] }
    rescue Coding::Error => error
      unavailable(error.message)
    end

    private

    def unavailable(detail)
      { passed: false, applicable: true, findings: [ finding("artifact_inspection_unavailable", detail) ] }
    end

    def finding(type, detail)
      { "type" => type, "detail" => detail }
    end
  end
end
