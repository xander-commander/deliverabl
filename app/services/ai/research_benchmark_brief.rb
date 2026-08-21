module Ai
  # Independently researches leading comparable products for a project's category,
  # even when the user didn't name one, and persists a concise reusable digest
  # (BenchmarkBrief) that gets injected into requirements, roadmap, implementation
  # prompts, and final QA. This is a benchmark to build toward, never a cloning
  # instruction — see BenchmarkBrief#to_prompt_fragment for the guardrail text
  # that always accompanies it.
  class ResearchBenchmarkBrief < Generation
    MAX_OUTPUT_TOKENS = 3_000
    MAX_COMPARABLE_PRODUCTS = 5
    MAX_LIST_ITEMS = 8

    SCHEMA = {
      type: "object",
      additionalProperties: false,
      required: %w[comparable_products functional_patterns visual_conventions summary],
      properties: {
        comparable_products: { type: "array", items: { type: "string" } },
        functional_patterns: { type: "array", items: { type: "string" } },
        visual_conventions: { type: "array", items: { type: "string" } },
        summary: { type: "string" }
      }
    }.freeze

    INSTRUCTIONS = <<~PROMPT.freeze
      You identify the strongest, most successful products in the same category as a
      project being planned, so it is not designed in a vacuum.

      Independently identify 3-5 leading, successful products in this category. If the
      user named a product they consider similar, include it, but still examine other
      strong products in the category rather than treating the named product as the
      only reference. Never invent products that do not exist.

      Return two distinct kinds of findings, because they are used differently later:

      1. functional_patterns: recurring, successful patterns shared by multiple of
         these products — information architecture, navigation, onboarding, primary
         workflows, interaction models, feature organization, screen hierarchy,
         density, empty states, editing experiences, search/filter patterns, dashboard
         composition, terminology, and how mature products in this category reduce
         friction.
      2. visual_conventions: what a *current*, non-outdated interface in this category
         actually looks and feels like today — typography scale, spacing/density norms,
         component styling conventions (buttons, cards, navigation), color usage
         patterns, modern empty/loading/error-state treatment, responsive conventions.
         This is specifically about avoiding a generic or dated appearance, not about
         functionality.

      Then write a concise summary that synthesizes both into guidance for building a
      new, original product in this category. This is a quality benchmark, not a
      cloning instruction: never suggest copying branding, logos, proprietary text or
      assets, exact color systems, or reproducing an interface pixel-for-pixel. The
      customer's own project requirements always take priority over anything found
      here — do not suggest adding functionality the customer did not ask for.
    PROMPT

    def initialize(project:, user:, user_provided_comparables: [], client:)
      @project = project
      @user = user
      @user_provided_comparables = Array(user_provided_comparables).filter_map { |value| value.to_s.strip.presence }
      @client = client
    end

    def call
      with_quota(:benchmark_research) do
        result = @client.generate(
          instructions: INSTRUCTIONS,
          input: input_text,
          schema_name: "benchmark_brief",
          schema: SCHEMA,
          feature: :benchmark_research,
          max_output_tokens: MAX_OUTPUT_TOKENS
        )
        [ normalize_data(result.data), result ]
      end
    end

    private

    attr_reader :project, :user

    def input_text = [
      "Project: #{project.name}",
      ("Project description: #{project.description}" if project.description.present?),
      "Project type: #{project.project_kind_label}",
      (@user_provided_comparables.any? ? "User-named comparable product(s): #{@user_provided_comparables.join(', ')}" : "The user did not name a comparable product.")
    ].compact.join("\n\n")

    def normalize_data(data)
      {
        comparable_products: string_list(data["comparable_products"], MAX_COMPARABLE_PRODUCTS),
        functional_patterns: string_list(data["functional_patterns"], MAX_LIST_ITEMS),
        visual_conventions: string_list(data["visual_conventions"], MAX_LIST_ITEMS),
        summary: data["summary"].to_s.strip,
        user_provided_comparables: @user_provided_comparables
      }
    end

    def string_list(value, limit)
      Array(value).filter_map { |item| item.to_s.squish.presence }.uniq.first(limit)
    end
  end
end
