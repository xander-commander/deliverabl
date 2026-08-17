module Ai
  class FinalizeRequirements < Generation
    MAX_OUTPUT_TOKENS = 8_000
    RESOLVED_STATE = "resolved"
    DEFERRED_STATE = "deferred"
    QUESTION_STOP_WORDS = Set.new(%w[
      a an and application are as at basic be by can choice choices do does e eg
      for from how i in is it need needed needs of on option options or product
      project should support supported supports system systems that the their them
      there these this to type types use used uses using what when where which who
      why will with work works would
    ]).freeze

    INSTRUCTIONS = <<~PROMPT.freeze
      You finalize an existing project requirements draft after the user responds to important unresolved decisions.

      Decision state is authoritative. Apply only decisions whose state is "resolved". Treat their response as confirmed product scope and update the most relevant requirements, required-for-completion scope, workflow, constraint, or completion criterion. Semantically reconcile every Open question against the resolved decision and its answer: remove a question whenever the answer resolves its substance, even when it uses different wording. Preserve genuinely separate unresolved behavior. Do not broaden a concise answer into unsupported features or implementation choices.

      Keep Open questions only when the answer would materially change project scope, product behavior, a key workflow, completion criteria, or the roadmap. Make conservative assumptions about ordinary implementation details, obvious supporting fields, and standard behavior needed for a confirmed workflow; do not ask the user to design those details.

      A decision whose state is "deferred" is explicitly unresolved and has no response. Keep its question in Open questions and do not infer or select an answer. Preserve all unrelated draft content and uncertainty. Return the complete finalized requirements structure in the supplied schema.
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
          feature: :requirements_finalization,
          max_output_tokens: MAX_OUTPUT_TOKENS
        )
        data = normalize_draft(result.data)
        remove_deferred_choice_assumptions!(data)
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
        if section.nil? && key == "required_for_completion"
          section = source["mvp_must_haves"] || source[:mvp_must_haves]
        end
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
        response.presence || "Decide later"
      end
    end

    def decisions_with_responses
      @decisions.map do |decision|
        response = @responses.fetch(decision)
        deferred = response == "Decide later"
        decision.slice("id", "question").merge(
          "state" => deferred ? DEFERRED_STATE : RESOLVED_STATE,
          "response" => deferred ? nil : response
        )
      end
    end

    def remove_deferred_choice_assumptions!(data)
      deferred_decisions = @decisions.select { |decision| @responses.fetch(decision) == "Decide later" }
      return if deferred_decisions.empty?

      array_section_keys = GenerateRequirements::SECTION_KEYS - %w[project_overview problem open_questions]
      array_section_keys.each do |key|
        original_items = Array(@draft[key])
        data[key] = Array(data[key]).reject do |item|
          next false if original_items.any? { |original| original.casecmp?(item) }

          deferred_decisions.any? { |decision| deferred_choice_assumption?(item, decision) }
        end
      end

      %w[project_overview problem].each do |key|
        if deferred_decisions.any? { |decision| deferred_choice_assumption?(data[key], decision) }
          data[key] = @draft[key]
        end
      end
    end

    def deferred_choice_assumption?(item, decision)
      item_text = item.to_s.downcase.gsub(/[^a-z0-9]+/, " ").squish
      item_terms = question_terms(item)
      question_overlap = (item_terms & question_terms(decision["question"])).size

      decision["choices"].any? do |choice|
        choice_text = choice.to_s.downcase.gsub(/[^a-z0-9]+/, " ").squish
        next true if choice_text.present? && item_text.include?(choice_text)

        choice_terms = question_terms(choice)
        shared_choice_terms = (item_terms & choice_terms).size
        enough_choice_terms = choice_terms.one? ? shared_choice_terms == 1 : shared_choice_terms >= 2 && shared_choice_terms.fdiv(choice_terms.size) >= 0.6
        enough_choice_terms && (question_overlap.positive? || shared_choice_terms == choice_terms.size)
      end
    end

    def enforce_open_questions!(data)
      questions = Array(data["open_questions"])
      @decisions.each do |decision|
        question = decision["question"]
        if @responses.fetch(decision) == "Decide later"
          questions << question unless questions.any? { |item| same_decision_question?(item, decision) }
        else
          questions.reject! { |item| same_decision_question?(item, decision, response: @responses.fetch(decision)) }
        end
      end
      data["open_questions"] = questions
    end

    def same_decision_question?(open_question, decision, response: nil)
      return true if open_question.to_s.casecmp?(decision["question"])

      decision_terms = question_terms("#{decision["id"]} #{decision["question"]} #{response}")
      open_question_terms = question_terms(open_question)
      shared_terms = decision_terms & open_question_terms
      return false if shared_terms.size < 2

      smaller_question_size = [ decision_terms.size, open_question_terms.size ].min
      union_size = (decision_terms | open_question_terms).size
      shared_terms.size.fdiv(smaller_question_size) >= 0.6 ||
        (shared_terms.size >= 3 && shared_terms.size.fdiv(union_size) >= 0.35)
    end

    def question_terms(value)
      value.to_s
        .downcase
        .gsub(/\((?:e\.g\.|for example|such as)[^)]*\)/, " ")
        .scan(/[a-z0-9]+/)
        .map { |term| normalized_question_term(term) }
        .reject { |term| term.length < 2 || QUESTION_STOP_WORDS.include?(term) }
        .to_set
    end

    def normalized_question_term(term)
      aliases = {
        "who" => "actor", "user" => "actor", "users" => "actor", "member" => "actor", "members" => "actor",
        "teammate" => "actor", "teammates" => "actor", "role" => "actor", "roles" => "actor",
        "permission" => "access", "permissions" => "access", "authorized" => "access", "authorization" => "access",
        "invitation" => "invite", "invitations" => "invite", "invited" => "invite", "inviting" => "invite",
        "view" => "manage", "edit" => "manage", "editing" => "manage", "edited" => "manage",
        "delete" => "manage", "deleting" => "manage", "deleted" => "manage", "management" => "manage"
      }
      return aliases.fetch(term) if aliases.key?(term)
      return term.delete_suffix("ed") if term.length > 5 && term.end_with?("ed")
      return term.delete_suffix("s") if term.length > 3 && term.end_with?("s") && !term.end_with?("ss")

      term
    end

    def final_schema
      GenerateRequirements::SCHEMA.deep_dup.tap do |schema|
        schema[:required] = GenerateRequirements::SECTION_KEYS
        schema[:properties].delete(:decisions)
      end
    end
  end
end
