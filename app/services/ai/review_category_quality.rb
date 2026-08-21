module Ai
  # OpenAI-graded design-quality check against the plan's hard requirement: a
  # project cannot pass by being functionally correct while looking generic or
  # unfinished. Deliberately single-page/best-effort — it judges from the real
  # deployed homepage's markup and text (not a claim of design intent), using the
  # benchmark brief's visual-conventions research as the target. Cross-screen
  # consistency can't be judged from one page; that's a known, stated limit, not
  # something this pretends to check.
  class ReviewCategoryQuality < Generation
    MAX_OUTPUT_TOKENS = 2_000
    MAX_INPUT_CHARACTERS = 12_000

    SCHEMA = {
      type: "object",
      additionalProperties: false,
      required: %w[feels_designed reasoning],
      properties: {
        feels_designed: { type: "boolean" },
        reasoning: { type: "string" }
      }
    }.freeze

    INSTRUCTIONS = <<~PROMPT.freeze
      You grade whether a deployed application's homepage looks like a design team
      built it, or like a generic/default/unfinished framework scaffold — using only
      the page title, whether a real favicon is present, and the visible text/markup
      structure supplied below, judged against the current visual conventions for
      this product category described in the benchmark research.

      Mark feels_designed false if the page reads as generic, templated, or
      unfinished — a missing or default favicon, no visible structure/hierarchy
      beyond raw text, or clear mismatch with the category's current visual
      conventions are all valid reasons to fail this. This is a single-page check;
      do not claim to have verified consistency across the whole application.
    PROMPT

    def initialize(project:, user:, benchmark_summary:, page_title:, has_favicon:, page_text:, client:)
      @project = project
      @user = user
      @benchmark_summary = benchmark_summary
      @page_title = page_title
      @has_favicon = has_favicon
      @page_text = page_text
      @client = client
    end

    def call
      with_quota(:category_quality_review) do
        result = @client.generate(
          instructions: INSTRUCTIONS,
          input: input_text,
          schema_name: "category_quality_review",
          schema: SCHEMA,
          feature: :category_quality_review,
          max_output_tokens: MAX_OUTPUT_TOKENS
        )
        [ { "feels_designed" => result.data["feels_designed"] == true, "reasoning" => result.data["reasoning"].to_s.strip.first(2_000) }, result ]
      end
    end

    private

    attr_reader :project, :user

    def input_text
      <<~TEXT
        Current visual conventions for this product category (from benchmark research):
        #{@benchmark_summary.to_s.first(MAX_INPUT_CHARACTERS)}

        Deployed homepage:
        - Title: #{@page_title.presence || "(none)"}
        - Real favicon present: #{@has_favicon}
        - Visible text/structure: #{@page_text.to_s.first(MAX_INPUT_CHARACTERS)}
      TEXT
    end
  end
end
