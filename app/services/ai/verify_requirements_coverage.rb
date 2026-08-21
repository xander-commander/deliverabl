module Ai
  # Independently judges, from real structural signals in the built repository
  # (routes and a file listing — not a completion claim from the coding agent),
  # whether the finalized requirements' key capabilities appear to actually be
  # implemented. Deliberately a structural/heuristic check, not full behavioral
  # testing of every capability — routes.rb and a file listing are strong but not
  # conclusive evidence. OpenAI, not Claude, for the same reason every other
  # independent verifier in this pipeline uses OpenAI: the model that wrote the
  # code should not grade its own homework.
  class VerifyRequirementsCoverage < Generation
    MAX_OUTPUT_TOKENS = 4_000
    MAX_INPUT_CHARACTERS = 20_000

    RESULT_SCHEMA = {
      type: "object",
      additionalProperties: false,
      required: %w[capability satisfied reasoning],
      properties: {
        capability: { type: "string" },
        satisfied: { type: "boolean" },
        reasoning: { type: "string" }
      }
    }.freeze

    SCHEMA = {
      type: "object",
      additionalProperties: false,
      required: [ "results" ],
      properties: { results: { type: "array", items: RESULT_SCHEMA } }
    }.freeze

    INSTRUCTIONS = <<~PROMPT.freeze
      You independently verify whether a Rails application's finalized requirements
      appear to actually be implemented, using only the structural evidence supplied
      below (the app's routes and a listing of its files) — not any claim that work
      is complete.

      Identify each concrete, checkable capability described in the requirements
      (e.g. "users can reset their password", "projects can be exported as PDF") and
      judge, from the routes/file evidence alone, whether it plausibly exists. If the
      evidence is ambiguous or missing, mark it not satisfied rather than assuming it
      exists — this is a coarse structural check, so err toward flagging gaps for a
      human to confirm rather than asserting confidence you don't have.
    PROMPT

    def initialize(project:, user:, requirements_text:, routes_text:, file_listing:, client:)
      @project = project
      @user = user
      @requirements_text = requirements_text
      @routes_text = routes_text
      @file_listing = file_listing
      @client = client
    end

    def call
      with_quota(:requirements_coverage_review) do
        result = @client.generate(
          instructions: INSTRUCTIONS,
          input: input_text,
          schema_name: "requirements_coverage_review",
          schema: SCHEMA,
          feature: :requirements_coverage_review,
          max_output_tokens: MAX_OUTPUT_TOKENS
        )
        [ { "results" => normalize(result.data["results"]) }, result ]
      end
    end

    private

    attr_reader :project, :user

    def input_text
      <<~TEXT
        Finalized requirements:
        #{@requirements_text.to_s.first(MAX_INPUT_CHARACTERS)}

        config/routes.rb:
        #{@routes_text.to_s.first(MAX_INPUT_CHARACTERS)}

        File listing:
        #{@file_listing.to_s.first(MAX_INPUT_CHARACTERS)}
      TEXT
    end

    def normalize(results)
      Array(results).filter_map do |result|
        next if result["capability"].blank?

        { "capability" => result["capability"].to_s.strip.first(300), "satisfied" => result["satisfied"] == true, "reasoning" => result["reasoning"].to_s.strip.first(2_000) }
      end
    end
  end
end
