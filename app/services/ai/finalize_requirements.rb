module Ai
  class FinalizeRequirements < Generation
    MAX_OUTPUT_TOKENS = 3_000

    INSTRUCTIONS = <<~PROMPT.freeze
      You finalize an existing project requirements draft after the user responds to important unresolved decisions.

      Treat each supplied answer as confirmed product scope and update the most relevant requirements, MVP scope, workflow, constraint, or completion criterion. Remove the corresponding question from Open questions. Do not broaden a concise answer into unsupported features or implementation choices.

      A response of "Decide later" is explicitly unresolved: keep its question in Open questions and do not turn any option into an assumed requirement. Preserve all unrelated draft content and uncertainty. Return the complete finalized requirements structure in the supplied schema.
    PROMPT

    def initialize(project:, user:, draft:, decisions:, responses:, client:)
      @project = project
      @user = user
      @draft = normalize_draft(draft)
      @decisions = normalize_decisions(decisions)
      @responses = normalize_responses(responses)
      @client = client
    end

    def call
      with_quota(:requirements_generation) do
        result = @client.generate(
          instructions: INSTRUCTIONS,
          input: JSON.pretty_generate({ project: project.name, draft: @draft, decisions: decisions_with_responses }),
          schema_name: "finalized_project_requirements",
          schema: final_schema,
          feature: :requirements_generation,
          max_output_tokens: MAX_OUTPUT_TOKENS
        )
        data = normalize_draft(result.data)
        enforce_open_questions!(data)
        [ { document: GenerateRequirements.render_document(data), draft: data }, result ]
      end
    end

    private

    attr_reader :project, :user

    def normalize_draft(value)
      source = value.respond_to?(:to_h) ? value.to_h : {}
      GenerateRequirements::SECTION_KEYS.index_with do |key|
        section = source[key] || source[key.to_sym]
        key.in?(%w[project_overview problem]) ? section.to_s : Array(section).filter_map { |item| item.to_s.strip.presence }
      end
    end

    def normalize_decisions(value)
      Array(value).filter_map do |decision|
        source = decision.respond_to?(:to_h) ? decision.to_h.stringify_keys : {}
        id = source["id"].to_s
        question = source["question"].to_s.squish
        next if id.blank? || question.blank?

        { "id" => id, "question" => question, "response_type" => source["response_type"], "choices" => Array(source["choices"]).map(&:to_s) }
      end
    end

    def normalize_responses(value)
      source = if value.respond_to?(:to_unsafe_h)
        value.to_unsafe_h
      elsif value.respond_to?(:to_h)
        value.to_h
      else
        {}
      end
      @decisions.index_with do |decision|
        response = source[decision["id"]] || source[decision["id"].to_sym]
        response = response.to_s.strip.first(GenerateRequirements::MAX_ANSWER_LENGTH)
        allowed = decision["choices"] + [ "Decide later" ]
        decision["response_type"] == "multiple_choice" && !allowed.include?(response) ? "Decide later" : response.presence || "Decide later"
      end
    end

    def decisions_with_responses
      @decisions.map { |decision| decision.merge("response" => @responses.fetch(decision)) }
    end

    def enforce_open_questions!(data)
      questions = Array(data["open_questions"])
      @decisions.each do |decision|
        question = decision["question"]
        if @responses.fetch(decision) == "Decide later"
          questions << question unless questions.any? { |item| item.casecmp?(question) }
        else
          questions.reject! { |item| item.casecmp?(question) }
        end
      end
      data["open_questions"] = questions
    end

    def final_schema
      GenerateRequirements::SCHEMA.deep_dup.tap do |schema|
        schema[:required] = GenerateRequirements::SECTION_KEYS
        schema[:properties].delete(:decisions)
      end
    end
  end
end
