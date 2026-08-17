require "test_helper"

class Ai::GenerateRequirementsTest < ActiveSupport::TestCase
  CapturingClient = Struct.new(:payload, :instructions, :input, :calls) do
    def generate(instructions:, input:, **arguments)
      self.calls ||= []
      calls << arguments.merge(instructions: instructions, input: input)
      self.instructions ||= instructions
      self.input ||= input
      Ai::Client::Result.new(data: payload, response_id: "resp_requirements_service")
    end
  end

  SequenceClient = Struct.new(:payloads, :calls) do
    def generate(**arguments)
      self.calls ||= []
      calls << arguments
      Ai::Client::Result.new(data: payloads.fetch(calls.length - 1), response_id: "resp_requirements_#{calls.length}")
    end
  end

  test "generates a reviewable document without treating uncertainty as confirmed scope" do
    project = projects(:public_website)
    payload = Ai::GenerateRequirements::SECTION_KEYS.index_with { |key| key.in?(%w[project_overview problem]) ? "Confirmed text" : [] }
    payload["open_questions"] = [ "Which authentication method should be used?" ]
    client = CapturingClient.new(payload)

    result = Ai::GenerateRequirements.new(
      project: project,
      user: users(:one),
      answers: Ai::GenerateRequirements::QUESTIONS.keys.index_with { |key| "Answer for #{key}" },
      client: client
    ).call

    assert_includes result[:document], "## Project overview"
    assert_includes result[:document], "## Open questions"
    assert_includes result[:document], "Which authentication method should be used?"
    assert_match(/Do not silently invent major features/, client.instructions)
    assert_includes client.input, "What absolutely needs to be part of this project?\nAnswer for required_for_completion"
    assert_includes result[:document], "## Required for completion"
    assert_not_includes result[:document], "MVP must-haves"
    assert project.ai_generations.find(result[:generation_id]).requirements_generation?
  end

  test "surfaces only provider-identified material decisions and always supports deferring them" do
    project = projects(:public_website)
    payload = Ai::GenerateRequirements::SECTION_KEYS.index_with { |key| key.in?(%w[project_overview problem]) ? "SignalNest" : [] }
    payload["open_questions"] = []
    payload["decisions"] = [
      { "id" => "theme-mode", "question" => "How should themes work in the completed project", "response_type" => "multiple_choice", "choices" => [ "Manual only", "AI suggested", "Both" ] },
      { "id" => "launch_context", "question" => "What launch constraint matters most?", "response_type" => "free_text", "choices" => [] }
    ]
    client = CapturingClient.new(payload)

    result = Ai::GenerateRequirements.new(
      project: project,
      user: users(:one),
      answers: Ai::GenerateRequirements::QUESTIONS.keys.index_with { "SignalNest answer" },
      client: client
    ).call

    assert_equal %w[theme_mode launch_context], result[:decisions].pluck("id")
    assert_equal %w[Manual\ only AI\ suggested Both], result[:decisions].first.fetch("choices")
    assert_includes result[:document], "How should themes work in the completed project?"
    assert_match(/small, useful set of decisions/, client.instructions)
    assert_match(/Do not create decisions for minor implementation details/, client.instructions)
    assert_match(/application always adds it/, client.instructions)
  end

  test "renders legacy stored MVP scope under completion language" do
    legacy = requirements_payload.except("required_for_completion").merge(
      "mvp_must_haves" => [ "Existing saved scope remains available" ]
    )

    document = Ai::GenerateRequirements.render_document(legacy)

    assert_includes document, "## Required for completion"
    assert_includes document, "Existing saved scope remains available"
    assert_not_includes document, "## MVP must-haves"
  end

  test "asks the provider to identify material decisions when a fresh draft has unresolved questions but no decisions" do
    project = projects(:public_website)
    draft = Ai::GenerateRequirements::SECTION_KEYS.index_with { |key| key.in?(%w[project_overview problem]) ? "SignalNest" : [] }
    draft["open_questions"] = [
      "What billing model and payment methods should the project support?",
      "How should tags and themes work?",
      "Are there future privacy or compliance considerations?"
    ]
    draft["decisions"] = []
    extracted = {
      "decisions" => [
        {
          "id" => "billing_model",
          "question" => "Which billing model should the project use?",
          "response_type" => "multiple_choice",
          "choices" => [ "Subscription-based payments", "One-time payments" ]
        },
        {
          "id" => "theme_workflow",
          "question" => "How should themes be created in the project?",
          "response_type" => "multiple_choice",
          "choices" => [ "Manual only", "AI suggested", "Both" ]
        }
      ]
    }
    client = SequenceClient.new([ draft, extracted ])

    result = Ai::GenerateRequirements.new(
      project: project,
      user: users(:one),
      answers: signal_nest_answers,
      client: client
    ).call

    assert_equal %w[billing_model theme_workflow], result[:decisions].pluck("id")
    assert_equal 2, client.calls.size
    assert_equal Ai::GenerateRequirements::DECISIONS_SCHEMA, client.calls.second.fetch(:schema)
    assert_match(/Do not turn every Open question into a decision/, client.calls.second.fetch(:instructions))
    assert_includes client.calls.second.fetch(:input), "Are there future privacy or compliance considerations?"
    assert_includes result[:document], "Which billing model should the project use?"
    assert_includes result[:document], "Are there future privacy or compliance considerations?"
  end

  test "finalization removes answered decision questions by meaning and preserves unresolved and unrelated questions" do
    project = projects(:public_website)
    draft = Ai::GenerateRequirements::SECTION_KEYS.index_with { |key| key.in?(%w[project_overview problem]) ? "SignalNest" : [] }
    billing_question = "What payment methods and billing models should the basic billing support (e.g., subscription, pay-as-you-go)?"
    draft["open_questions"] = [
      billing_question,
      "Should mentions send email notifications?",
      "How long should feedback be retained?",
      "Should the basic billing system support refunds?"
    ]
    decisions = [
      { "id" => "billing_model", "question" => "What billing model should the basic billing system support?", "response_type" => "multiple_choice", "choices" => [ "Subscription-based payments", "Pay as you go" ] },
      { "id" => "mention_notifications", "question" => "Should mentions send email notifications?", "response_type" => "multiple_choice", "choices" => [ "In-app only", "In-app + email" ] },
      { "id" => "retention", "question" => "How long should feedback be retained?", "response_type" => "free_text", "choices" => [] }
    ]
    payload = draft.deep_dup
    payload["core_requirements"] = [ "The basic billing system supports subscription-based payments" ]
    payload["open_questions"] = [
      billing_question,
      "Should email notifications be sent when teammates are mentioned?",
      "Should the basic billing system support refunds?"
    ]
    client = CapturingClient.new(payload)

    result = Ai::FinalizeRequirements.new(
      project: project,
      user: users(:one),
      draft: draft,
      decisions: decisions,
      responses: { "billing_model" => "Subscription-based payments", "mention_notifications" => "Decide later" },
      client: client
    ).call

    assert_includes result[:document], "The basic billing system supports subscription-based payments"
    assert_not_includes result[:document], billing_question
    assert_includes result[:document], "Should email notifications be sent when teammates are mentioned?"
    assert_not_includes result[:document], "Should mentions send email notifications?"
    assert_includes result[:document], "How long should feedback be retained?"
    assert_includes result[:document], "Should the basic billing system support refunds?"
    assert_includes client.input, '"response": "Subscription-based payments"'
    assert_includes client.input, '"state": "deferred"'
    assert_includes client.input, '"response": null'
    assert_match(/explicitly unresolved/, client.instructions)
  end

  test "first and later multiple choice options are incorporated exactly" do
    project = projects(:public_website)
    question = "Which review workflow should be used?"
    decision = { "id" => "review_workflow", "question" => question, "response_type" => "multiple_choice", "choices" => [ "Guided review", "Self-service review", "Assisted review" ] }

    [ "Guided review", "Assisted review" ].each do |selected_option|
      draft = requirements_draft_with(question)
      payload = draft.deep_dup
      payload["core_requirements"] = [ "The workflow uses #{selected_option}" ]
      payload["open_questions"] = []
      client = CapturingClient.new(payload)

      result = Ai::FinalizeRequirements.new(
        project: project,
        user: users(:one),
        draft: draft,
        decisions: [ decision ],
        responses: { "review_workflow" => selected_option },
        client: client
      ).call

      assert_includes result[:document], "The workflow uses #{selected_option}"
      assert_not_includes result[:document], question
      assert_includes client.input, '"state": "resolved"'
      assert_includes client.input, %("response": "#{selected_option}")
    end
  end

  test "resolved answers remove semantically equivalent questions without removing distinct behavior" do
    project = projects(:public_website)
    question = "How should workspace roles and permissions work?"
    decision = { "id" => "workspace_permissions", "question" => question, "response_type" => "multiple_choice", "choices" => [ "Equal permissions", "Admin and member roles" ] }
    draft = requirements_draft_with(
      question,
      "Who can view, edit, or delete workspace content?",
      "Should invitations expire after a fixed period?"
    )
    payload = draft.deep_dup
    payload["core_requirements"] = [ "All workspace teammates have equal permissions and any member can manage workspace content" ]
    payload["open_questions"] = [
      "Who can view, edit, or delete workspace content?",
      "Should invitations expire after a fixed period?"
    ]

    result = Ai::FinalizeRequirements.new(
      project: project,
      user: users(:one),
      draft: draft,
      decisions: [ decision ],
      responses: { "workspace_permissions" => "All workspace teammates have equal permissions and any member can manage workspace content" },
      client: CapturingClient.new(payload)
    ).call

    assert_not_includes result[:document], "Who can view, edit, or delete workspace content?"
    assert_includes result[:document], "Should invitations expire after a fixed period?"
  end

  test "a custom multiple choice response is resolved rather than fabricated or deferred" do
    question = "Which billing model should the product use?"
    decision = { "id" => "billing", "question" => question, "response_type" => "multiple_choice", "choices" => [ "One paid plan", "Free plus paid" ] }
    draft = requirements_draft_with(question)
    payload = draft.deep_dup
    payload["core_requirements"] = [ "Billing uses annual contracts negotiated with each customer" ]
    payload["open_questions"] = []
    client = CapturingClient.new(payload)

    Ai::FinalizeRequirements.new(
      project: projects(:public_website),
      user: users(:one),
      draft: draft,
      decisions: [ decision ],
      responses: { "billing" => "Annual contracts negotiated with each customer" },
      client: client
    ).call

    submitted = JSON.parse(client.input).fetch("decisions").sole
    assert_equal "resolved", submitted.fetch("state")
    assert_equal "Annual contracts negotiated with each customer", submitted.fetch("response")
  end

  test "explicitly deferred and unanswered decisions cannot incorporate a substantive option" do
    project = projects(:public_website)
    question = "Which access model should collaborators use?"
    decision = { "id" => "access_model", "question" => question, "response_type" => "multiple_choice", "choices" => [ "Read only", "Can edit", "Full access" ] }

    [ { "access_model" => "Decide later" }, {} ].each do |responses|
      draft = requirements_draft_with(question)
      payload = draft.deep_dup
      payload["core_requirements"] = [ "Collaborators have read-only access" ]
      payload["key_workflows"] = [ "A read-only collaborator reviews the work" ]
      payload["required_for_completion"] = [ "Read-only collaborator permissions" ]
      payload["completion_criteria"] = [ "Read-only access works for collaborators" ]
      payload["open_questions"] = []
      client = CapturingClient.new(payload)

      result = Ai::FinalizeRequirements.new(
        project: project,
        user: users(:one),
        draft: draft,
        decisions: [ decision ],
        responses: responses,
        client: client
      ).call

      assert_includes result[:document], question
      assert_not_includes result[:document], "read-only"
      assert_not_includes result[:document], "Read-only"
      assert_includes client.input, '"state": "deferred"'
      assert_includes client.input, '"response": null'
      assert_not_includes client.input, '"choices"'
    end
  end

  test "resolved and deferred decisions finalize independently" do
    project = projects(:public_website)
    payment_question = "Which payment method should checkout accept?"
    access_question = "Which access model should collaborators use?"
    decisions = [
      { "id" => "payment_method", "question" => payment_question, "response_type" => "multiple_choice", "choices" => [ "Cards", "Bank transfer" ] },
      { "id" => "access_model", "question" => access_question, "response_type" => "multiple_choice", "choices" => [ "Read only", "Can edit" ] }
    ]
    draft = requirements_draft_with(payment_question, access_question)
    payload = draft.deep_dup
    payload["core_requirements"] = [ "Checkout accepts cards", "Collaborators have read-only access" ]
    payload["open_questions"] = []
    client = CapturingClient.new(payload)

    result = Ai::FinalizeRequirements.new(
      project: project,
      user: users(:one),
      draft: draft,
      decisions: decisions,
      responses: { "payment_method" => "Cards", "access_model" => "Decide later" },
      client: client
    ).call

    assert_includes result[:document], "Checkout accepts cards"
    assert_not_includes result[:document], payment_question
    assert_includes result[:document], access_question
    assert_not_includes result[:document], "read-only"
    submitted_decisions = JSON.parse(client.input).fetch("decisions")
    assert_equal({ "id" => "payment_method", "question" => payment_question, "state" => "resolved", "response" => "Cards" }, submitted_decisions.first)
    assert_equal({ "id" => "access_model", "question" => access_question, "state" => "deferred", "response" => nil }, submitted_decisions.second)
  end

  test "coding answers preserve supplied technical context" do
    client = CapturingClient.new(requirements_payload)
    Ai::GenerateRequirements.new(
      project: projects(:public_website), user: users(:one), client: client,
      answers: base_answers.merge(
        build_method: Ai::GenerateRequirements::BUILD_METHODS.first,
        tech_stack: "Rails and PostgreSQL", outside_services: "Stripe",
        hosting: "Render", technical_decisions: "Use Hotwire"
      )
    ).call

    assert_includes client.input, "What tech stack are you using, if you know?\nRails and PostgreSQL"
    assert_includes client.input, "Any APIs or outside services you already know you’ll use?\nStripe"
    assert_includes client.input, "Where do you plan to deploy or host it, if you know?\nRender"
    assert_includes client.input, "Any other technical decisions already made?\nUse Hotwire"
  end

  test "no-code answers exclude unasked infrastructure context" do
    client = CapturingClient.new(requirements_payload)
    Ai::GenerateRequirements.new(
      project: projects(:public_website), user: users(:one), client: client,
      answers: base_answers.merge(
        build_method: Ai::GenerateRequirements::BUILD_METHODS.second,
        no_code_builder: "Lovable", no_code_context: "Stripe for payments",
        tech_stack: "stale PostgreSQL value", hosting: "stale AWS value"
      )
    ).call

    assert_includes client.input, "What are you using to build it?\nLovable"
    assert_includes client.input, "Anything else you already know you’ll use?\nStripe for payments"
    assert_not_includes client.input, "What tech stack"
    assert_not_includes client.input, "Where do you plan to deploy"
    assert_not_includes client.input, "stale PostgreSQL value"
    assert_not_includes client.input, "stale AWS value"
  end

  test "unsure builders receive no technical questions" do
    client = CapturingClient.new(requirements_payload)
    Ai::GenerateRequirements.new(
      project: projects(:public_website), user: users(:one), client: client,
      answers: base_answers.merge(
        build_method: Ai::GenerateRequirements::BUILD_METHODS.fourth,
        tech_stack: "stale stack", no_code_builder: "stale builder",
        external_builder_decisions: "stale decision"
      )
    ).call

    assert_includes client.input, "How are you planning to build this?\nI’m not sure yet"
    Ai::GenerateRequirements::CONDITIONAL_BUILD_QUESTIONS.each_value do |question|
      assert_not_includes client.input, question
    end
    assert_not_includes client.input, "stale"
  end

  private

  def requirements_payload
    Ai::GenerateRequirements::SECTION_KEYS.index_with { |key| key.in?(%w[project_overview problem]) ? "Confirmed text" : [] }
      .merge("decisions" => [])
  end

  def base_answers
    Ai::GenerateRequirements::CORE_QUESTIONS.keys.index_with { |key| "Answer for #{key}" }
  end

  def requirements_draft_with(*open_questions)
    Ai::GenerateRequirements::SECTION_KEYS.index_with do |key|
      if key.in?(%w[project_overview problem])
        "Confirmed existing scope"
      elsif key == "open_questions"
        open_questions
      else
        []
      end
    end
  end

  def signal_nest_answers
    {
      building: "A simple app called SignalNest for keeping track of customer feedback and figuring out what people are asking for.",
      audience: "Mostly founders and small product teams. People who are getting a decent amount of customer feedback but don’t need some huge complicated system.",
      problem: "Feedback ends up everywhere — emails, calls, notes, support messages, whatever. After a while you forget who asked for what and it’s hard to tell what customers actually care about.",
      capabilities: "Add feedback, connect it to customers, organize it with tags and themes, search through it, and see what keeps coming up. I also want teammates to be able to comment and work together on it.",
      required_for_completion: "People need to be able to sign up, create a workspace, invite teammates, add and organize feedback, keep track of customers, search and filter things, comment and mention teammates, and see the main themes in their feedback. We’ll also need basic billing so people can actually pay for it.",
      later: "Dark mode, bulk actions, advanced analytics, fancy dashboards, lots of integrations, enterprise stuff, and anything else that isn’t really necessary to make the core product useful.",
      additional_context: "I want it to feel really simple and polished. More like a focused modern SaaS than a big enterprise tool. I’d rather have fewer features that work really well than try to do everything."
    }
  end
end
