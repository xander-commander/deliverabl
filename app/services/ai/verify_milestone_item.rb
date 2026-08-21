module Ai
  # Independently judges whether specific milestone items were actually implemented,
  # using OpenAI — deliberately not Claude, so the model that wrote the code doesn't
  # grade its own homework. Judges from the real content of the changed files, never
  # from a completion claim.
  class VerifyMilestoneItem < Generation
    MAX_OUTPUT_TOKENS = 4_000
    MAX_FILE_CHARACTERS = 20_000

    RESULT_SCHEMA = {
      type: "object",
      additionalProperties: false,
      required: %w[item_id satisfied reasoning],
      properties: {
        item_id: { type: "string" },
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
      You independently verify whether specific milestone items were actually
      implemented, using only the real content of the changed files supplied below.
      Do not trust any claim that work is complete — judge strictly from the evidence.

      Mark an item satisfied only if the changed files show it is genuinely
      implemented in a way that would work end-to-end. If the evidence is
      insufficient, missing, or contradicts the item, mark it not satisfied and
      explain concisely what is missing. Return one result per supplied item, using
      its exact item_id.
    PROMPT

    def initialize(project:, user:, milestone:, items:, file_contents:, client:)
      @project = project
      @user = user
      @milestone = milestone
      @items = items
      @file_contents = file_contents
      @client = client
    end

    def call
      with_quota(:milestone_verification) do
        result = @client.generate(
          instructions: INSTRUCTIONS,
          input: input_text,
          schema_name: "milestone_verification",
          schema: SCHEMA,
          feature: :milestone_verification,
          max_output_tokens: MAX_OUTPUT_TOKENS
        )
        [ { "results" => normalize(result.data["results"]) }, result ]
      end
    end

    private

    attr_reader :project, :user

    def input_text
      items_text = @items.map { |item| "- id: #{item.id}\n  name: #{item.name}" }.join("\n")
      files_text = @file_contents.map { |path, content| "### #{path}\n#{content.to_s.first(MAX_FILE_CHARACTERS)}" }.join("\n\n")
      <<~TEXT
        Milestone: #{@milestone.name}

        Items to verify:
        #{items_text}

        Changed files:
        #{files_text.presence || "(no files were reported as changed)"}
      TEXT
    end

    def normalize(results)
      valid_ids = @items.map { |item| item.id.to_s }
      Array(results).filter_map do |result|
        item_id = result["item_id"].to_s
        next unless valid_ids.include?(item_id)

        { "item_id" => item_id, "satisfied" => result["satisfied"] == true, "reasoning" => result["reasoning"].to_s.strip.first(2_000) }
      end
    end
  end
end
