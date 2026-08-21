module Autonomous
  module Phases
    class ResearchProductCategory
      def initialize(build)
        @build = build
      end

      def call
        return :advance if @build.benchmark_brief.present?

        project = @build.project
        result = Ai::ResearchBenchmarkBrief.new(
          project: project,
          user: project.creator,
          user_provided_comparables: project.comparable_products,
          client: Rails.application.config.x.ai.client_factory.call
        ).call

        @build.create_benchmark_brief!(
          comparable_product_names: result[:comparable_products],
          user_provided_comparables: result[:user_provided_comparables],
          research_payload: { functional_patterns: result[:functional_patterns], visual_conventions: result[:visual_conventions] },
          summary_text: result[:summary],
          generation_id: result[:generation_id]
        )
        :advance
      rescue Ai::Error => error
        Rails.logger.warn(event: "autonomous_build_research_failed", autonomous_build_id: @build.id, error_class: error.class.name)
        :retry
      end
    end
  end
end
