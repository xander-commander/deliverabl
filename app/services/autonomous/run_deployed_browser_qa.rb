module Autonomous
  # Independent browser-level verification of the real deployed application — the
  # mandatory gate before a build can reach `ready`. Deliberately shallow for now:
  # confirms the deployed homepage actually renders and doesn't show a generic
  # framework error page. Deeper per-workflow checks (specific user flows, generated
  # artifacts, requirements coverage) are separate, not-yet-built services
  # (Autonomous::VerifyRequirementsCoverage, Autonomous::InspectGeneratedArtifacts) —
  # this only answers "does the live app come up and render," same honesty boundary
  # Autonomous::VerifyDeploymentHealth draws at the HTTP level.
  class RunDeployedBrowserQa
    ERROR_MARKERS = [
      "We're sorry, but something went wrong",
      "The page you were looking for doesn't exist",
      "Internal Server Error",
      "ActionController::RoutingError",
      "ActiveRecord::"
    ].freeze

    def initialize(url:, session: nil)
      @url = url
      @owns_session = session.nil?
      @session = session
    end

    def call
      session = @session ||= DeployedBrowserSession.open
      session.visit(@url)

      findings = []
      findings << finding("blank_page", "The deployed homepage rendered no visible content.") if session.text.to_s.strip.blank?
      ERROR_MARKERS.each do |marker|
        next unless session.text.to_s.include?(marker)

        findings << finding("error_page_detected", "The deployed homepage shows an error indicator: \"#{marker}\"")
      end

      { passed: findings.empty?, findings: findings, page_title: session.title }
    rescue StandardError => error
      { passed: false, findings: [ finding("browser_qa_unavailable", error.message) ] }
    ensure
      session&.driver&.quit if @owns_session
    end

    private

    def finding(type, detail)
      { "type" => type, "detail" => detail }
    end
  end
end
