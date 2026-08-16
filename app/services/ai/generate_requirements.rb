module Ai
  class GenerateRequirements < Generation
    MAX_ANSWER_LENGTH = 4_000
    MAX_OUTPUT_TOKENS = 8_000
    MAX_DECISIONS = 12

    CORE_QUESTIONS = {
      building: "What are you building?",
      audience: "Who is it for?",
      problem: "What problem are you trying to solve?",
      capabilities: "What should someone be able to do when it’s finished?",
      mvp: "Are you building an MVP?",
      first_version: "What absolutely needs to work in the first version?",
      later: "What can wait until later?"
    }.freeze
    BUILD_METHOD_QUESTION = "How are you planning to build this?".freeze
    BUILD_METHODS = [
      "I’m coding it myself",
      "I’m using an AI / no-code builder",
      "Someone else is building it",
      "I’m not sure yet"
    ].freeze
    CONDITIONAL_BUILD_QUESTIONS = {
      tech_stack: "What tech stack are you using, if you know?",
      outside_services: "Any APIs or outside services you already know you’ll use?",
      hosting: "Where do you plan to deploy or host it, if you know?",
      technical_decisions: "Any other technical decisions already made?",
      no_code_builder: "What are you using to build it?",
      no_code_context: "Anything else you already know you’ll use?",
      external_builder_decisions: "Are any tools, platforms, or technical choices already decided?"
    }.freeze
    QUESTIONS = CORE_QUESTIONS
      .merge(build_method: BUILD_METHOD_QUESTION)
      .merge(CONDITIONAL_BUILD_QUESTIONS)
      .merge(additional_context: "Anything else Deliverabl should know?")
      .freeze

    REQUIRED_ANSWERS = %i[building audience problem capabilities mvp first_version].freeze
    SECTION_KEYS = %w[
      project_overview target_users problem goals core_requirements key_workflows
      mvp_must_haves later constraints completion_criteria open_questions
    ].freeze

    DECISION_SCHEMA = {
      type: "object",
      additionalProperties: false,
      required: %w[id question response_type choices],
      properties: {
        id: { type: "string" },
        question: { type: "string" },
        response_type: { type: "string", enum: %w[multiple_choice free_text] },
        choices: { type: "array", items: { type: "string" } }
      }
    }.freeze

    DECISIONS_SCHEMA = {
      type: "object",
      additionalProperties: false,
      required: [ "decisions" ],
      properties: {
        decisions: { type: "array", items: DECISION_SCHEMA }
      }
    }.freeze

    SCHEMA = {
      type: "object",
      additionalProperties: false,
      required: [ *SECTION_KEYS, "decisions" ],
      properties: {
        project_overview: { type: "string" },
        target_users: { type: "array", items: { type: "string" } },
        problem: { type: "string" },
        goals: { type: "array", items: { type: "string" } },
        core_requirements: { type: "array", items: { type: "string" } },
        key_workflows: { type: "array", items: { type: "string" } },
        mvp_must_haves: { type: "array", items: { type: "string" } },
        later: { type: "array", items: { type: "string" } },
        constraints: { type: "array", items: { type: "string" } },
        completion_criteria: { type: "array", items: { type: "string" } },
        open_questions: { type: "array", items: { type: "string" } },
        decisions: { type: "array", items: DECISION_SCHEMA }
      }
    }.freeze

    INSTRUCTIONS = <<~PROMPT.freeze
      You create concise, practical project requirements for Deliverabl users who may have an idea but no product-management documentation.

      Use only the supplied questionnaire answers as confirmed requirements. Do not silently invent major features, integrations, technical choices, business rules, security requirements, or launch commitments. Put missing decisions in Open questions. You may include a useful inference only when it is clearly prefixed with "Suggestion:".

      Write plain language, preserve the user's terminology, and avoid implementation detail unless the user supplied it. Separate first-version must-haves from work that can wait. Completion criteria must be observable outcomes grounded in the answers. Keep the result concise and useful for milestone planning.

      Match technical specificity to the user's chosen build method. If they are coding it themselves, retain the stack, services, hosting, and decisions they supplied without adding unconfirmed choices. For an AI or no-code builder, stay practical and non-technical; do not introduce database, backend architecture, hosting infrastructure, authentication-provider, or deployment-pipeline decisions they did not volunteer. If someone else is building it, retain only choices already decided. If they are not sure how it will be built, ask no technical follow-up questions and keep the requirements implementation-agnostic.

      Also return a small, useful set of decisions for unresolved questions that could materially change requirements, MVP scope, a key workflow, or milestone planning. Do not create decisions for minor implementation details. Every decision question must also appear in Open questions. Use multiple_choice when a few distinct product choices are useful, otherwise use free_text. Supply 2–4 concise choices for multiple_choice and no choices for free_text. Do not include "Decide later" in choices; the application always adds it. Use a short stable id containing only lowercase letters, numbers, and underscores. Return no decisions when there are no material unresolved choices.
    PROMPT

    DECISION_INSTRUCTIONS = <<~PROMPT.freeze
      You identify the small, useful set of unresolved product decisions that need user input before project requirements are finalized.

      Review the questionnaire and generated requirements together. Return decisions only for ambiguity that could materially change confirmed requirements, MVP scope, a key workflow, or milestone planning. Do not turn every Open question into a decision, and do not create decisions for minor implementation details, speculative future concerns, or questions that do not need to block useful planning. Do not invent ambiguity that is not grounded in the supplied questionnaire or draft.

      Use multiple_choice when a few distinct product choices are useful, otherwise use free_text. Supply 2–4 concise choices for multiple_choice and no choices for free_text. Do not include "Decide later" in choices; the application always adds it. Use a short stable id containing only lowercase letters, numbers, and underscores. Return no decisions when there are no material unresolved choices.
    PROMPT

    def initialize(project:, user:, answers:, client:)
      @project = project
      @user = user
      @answers = QUESTIONS.keys.index_with { |key| answers[key].to_s.strip.first(MAX_ANSWER_LENGTH) }
      remove_irrelevant_build_answers!
      @client = client
    end

    def call
      validate_answers!
      with_quota(:requirements_generation) do
        result = @client.generate(
          instructions: INSTRUCTIONS,
          input: questionnaire_text,
          schema_name: "project_requirements",
          schema: SCHEMA,
          feature: :requirements_generation,
          max_output_tokens: MAX_OUTPUT_TOKENS
        )
        data = normalize_data(result.data)
        if data["decisions"].empty? && data["open_questions"].any?
          decision_result = identify_material_decisions(data)
          data["decisions"] = normalize_decisions(decision_result.data["decisions"])
          add_decisions_to_open_questions(data)
          result = combine_results(result, decision_result)
        end
        [ { document: self.class.render_document(data), draft: data.slice(*SECTION_KEYS), decisions: data["decisions"] }, result ]
      end
    end

    private

    attr_reader :project, :user

    def validate_answers!
      missing = REQUIRED_ANSWERS.select { |key| @answers[key].blank? }
      raise Error, "Answer each required question before generating requirements." if missing.any?
      raise Error, "Choose Yes, No, or Not sure for the MVP question." unless @answers[:mvp].in?([ "Yes", "No", "Not sure" ])
    end

    def questionnaire_text
      questions = CORE_QUESTIONS.merge(build_method: BUILD_METHOD_QUESTION)
      questions.merge!(relevant_build_questions)
      questions[:additional_context] = QUESTIONS.fetch(:additional_context)
      [ "Project: #{project.name}", *questions.map { |key, question| "#{question}\n#{@answers[key].presence || '(No answer supplied)'}" } ].join("\n\n")
    end

    def relevant_build_questions
      case @answers[:build_method]
      when BUILD_METHODS.first
        CONDITIONAL_BUILD_QUESTIONS.slice(:tech_stack, :outside_services, :hosting, :technical_decisions)
      when BUILD_METHODS.second
        CONDITIONAL_BUILD_QUESTIONS.slice(:no_code_builder, :no_code_context)
      when BUILD_METHODS.third
        CONDITIONAL_BUILD_QUESTIONS.slice(:external_builder_decisions)
      else
        {}
      end
    end

    def remove_irrelevant_build_answers!
      relevant = relevant_build_questions.keys
      CONDITIONAL_BUILD_QUESTIONS.each_key { |key| @answers[key] = "" unless relevant.include?(key) }
    end

    def normalize_data(data)
      normalized = SECTION_KEYS.index_with { |key| data[key] }
      normalized["decisions"] = normalize_decisions(data["decisions"])
      normalized["open_questions"] = Array(normalized["open_questions"])
      add_decisions_to_open_questions(normalized)
      normalized
    end

    def add_decisions_to_open_questions(data)
      data["open_questions"] = Array(data["open_questions"])
      data["decisions"].each do |decision|
        question = decision["question"]
        data["open_questions"] << question unless data["open_questions"].any? { |item| item.to_s.casecmp?(question) }
      end
    end

    def identify_material_decisions(draft)
      @client.generate(
        instructions: DECISION_INSTRUCTIONS,
        input: JSON.pretty_generate({ questionnaire: questionnaire_text, requirements_draft: draft.slice(*SECTION_KEYS) }),
        schema_name: "project_requirement_decisions",
        schema: DECISIONS_SCHEMA,
        feature: :requirements_material_decisions,
        max_output_tokens: MAX_OUTPUT_TOKENS
      )
    end

    def combine_results(first, second)
      usage = %w[input_tokens output_tokens total_tokens].to_h do |key|
        value = first.usage.to_h[key].to_i + second.usage.to_h[key].to_i
        [ key, value.positive? ? value : nil ]
      end.compact
      Client::Result.new(
        data: second.data,
        response_id: second.response_id,
        request_id: second.request_id,
        model: second.model || first.model,
        usage: usage,
        elapsed_ms: first.elapsed_ms.to_i + second.elapsed_ms.to_i
      )
    end

    def normalize_decisions(value)
      seen = Set.new
      Array(value).first(MAX_DECISIONS).filter_map.with_index do |decision, index|
        question = decision["question"].to_s.squish
        next if question.blank?

        id = decision["id"].to_s.downcase.gsub(/[^a-z0-9]+/, "_").gsub(/\A_+|_+\z/, "").presence || "decision_#{index + 1}"
        id = "#{id}_#{index + 1}" if seen.include?(id)
        seen << id
        response_type = decision["response_type"] == "free_text" ? "free_text" : "multiple_choice"
        choices = response_type == "multiple_choice" ? Array(decision["choices"]).filter_map { |choice| choice.to_s.squish.presence }.uniq.first(4) : []
        response_type = "free_text" if choices.size < 2
        choices = [] if response_type == "free_text"
        normalized_question = normalized_open_question(question)
        { "id" => id, "question" => normalized_question, "response_type" => response_type, "choices" => choices }
      end
    end

    def normalized_open_question(question)
      question.end_with?("?") ? question : "#{question}?"
    end

    class << self
      def render_document(data)
        sections = [
          [ "Project overview", data["project_overview"] ],
          [ "Target users", data["target_users"] ],
          [ "Problem", data["problem"] ],
          [ "Goals", data["goals"] ],
          [ "Core requirements", data["core_requirements"] ],
          [ "Key workflows", data["key_workflows"] ],
          [ "MVP must-haves", data["mvp_must_haves"] ],
          [ "Can wait until later", data["later"] ],
          [ "Constraints and considerations", data["constraints"] ],
          [ "Completion and launch criteria", data["completion_criteria"] ],
          [ "Open questions", data["open_questions"] ]
        ]

        sections.map { |title, value| markdown_section(title, value) }.join("\n\n").strip
      end

      private

      def markdown_section(title, value)
        content = value.is_a?(Array) ? value.filter_map { |item| "- #{item.to_s.strip}" if item.present? }.join("\n") : value.to_s.strip
        content = "- None identified from the supplied answers." if content.blank?
        "## #{title}\n\n#{content}"
      end
    end
  end
end
