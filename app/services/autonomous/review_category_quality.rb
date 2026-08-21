module Autonomous
  # Extracts real signals from the live deployed homepage (title, favicon presence,
  # visible text) and hands them to Ai::ReviewCategoryQuality alongside this build's
  # BenchmarkBrief for an independent design-quality judgment. Single-page/best-effort
  # by design — see Ai::ReviewCategoryQuality's note.
  class ReviewCategoryQuality
    def initialize(build:, url:, session: nil, ai_client: Rails.application.config.x.ai.client_factory.call)
      @build = build
      @url = url
      @owns_session = session.nil?
      @session = session
      @ai_client = ai_client
    end

    def call
      session = @session ||= DeployedBrowserSession.open
      session.visit(@url)

      project = @build.project
      data = Ai::ReviewCategoryQuality.new(
        project: project, user: project.creator,
        benchmark_summary: @build.benchmark_brief&.summary_text,
        page_title: session.title, has_favicon: favicon_present?(session), page_text: session.text,
        client: @ai_client
      ).call

      passed = data["feels_designed"]
      { passed: passed, findings: passed ? [] : [ finding("design_quality_below_bar", data["reasoning"]) ] }
    rescue StandardError => error
      { passed: false, findings: [ finding("category_quality_unavailable", error.message) ] }
    ensure
      session&.driver&.quit if @owns_session
    end

    private

    def favicon_present?(session)
      session.has_selector?("link[rel*='icon']", visible: :all, wait: 0)
    rescue StandardError
      false
    end

    def finding(type, detail)
      { "type" => type, "detail" => detail }
    end
  end
end
