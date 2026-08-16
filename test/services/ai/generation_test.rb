require "test_helper"

class Ai::GenerationTest < ActiveSupport::TestCase
  FakeClient = Struct.new(:payload, :calls) do
    def generate(**)
      self.calls += 1
      Ai::Client::Result.new(data: payload, response_id: "resp_test")
    end
  end

  CapturingClient = Struct.new(:payload, :input, :instructions, :schema, :max_output_tokens, :calls) do
    def generate(input:, instructions:, schema:, max_output_tokens: nil, **)
      self.calls ||= []
      calls << { input: input, instructions: instructions, schema: schema, max_output_tokens: max_output_tokens }
      self.input ||= input
      self.instructions ||= instructions
      self.schema ||= schema
      self.max_output_tokens ||= max_output_tokens
      Ai::Client::Result.new(data: payload, response_id: "resp_file_test")
    end
  end

  SequenceClient = Struct.new(:payloads, :calls) do
    def generate(**arguments)
      self.calls ||= []
      calls << arguments
      Ai::Client::Result.new(
        data: payloads.fetch(calls.length - 1),
        response_id: "resp_#{calls.length}",
        request_id: "req_#{calls.length}",
        model: "test-model",
        usage: { "input_tokens" => 10, "output_tokens" => 5, "total_tokens" => 15 },
        elapsed_ms: 20
      )
    end
  end

  test "all important planning flows use centrally configured GPT-5.6 with proportional reasoning" do
    assert_equal ENV.fetch("OPENAI_MODEL", "gpt-5.6"), Rails.application.config.x.ai.model
    assert_equal ENV.fetch("OPENAI_PROJECT_PLAN_MODEL", Rails.application.config.x.ai.model), Rails.application.config.x.ai.project_plan_model
    assert_equal Rails.application.config.x.ai.project_plan_model, Rails.application.config.x.ai.model_for.call(:project_plan)
    assert_equal Rails.application.config.x.ai.project_plan_model, Rails.application.config.x.ai.model_for.call(:milestone_proposal)
    assert_equal Rails.application.config.x.ai.project_plan_model, Rails.application.config.x.ai.model_for.call(:additional_milestone)
    assert_equal Rails.application.config.x.ai.project_plan_model, Rails.application.config.x.ai.model_for.call(:milestone_work_audit)
    assert_equal Rails.application.config.x.ai.project_plan_model, Rails.application.config.x.ai.model_for.call(:milestone_roadmap_synthesis)
    assert_equal Rails.application.config.x.ai.project_plan_model, Rails.application.config.x.ai.model_for.call(:requirements_generation)
    assert_equal Rails.application.config.x.ai.project_plan_model, Rails.application.config.x.ai.model_for.call(:requirements_material_decisions)
    assert_equal Rails.application.config.x.ai.project_plan_model, Rails.application.config.x.ai.model_for.call(:requirements_finalization)
    assert_equal "high", Rails.application.config.x.ai.reasoning_effort_for.call(:project_plan)
    assert_equal "high", Rails.application.config.x.ai.reasoning_effort_for.call(:milestone_roadmap_synthesis)
    assert_equal "high", Rails.application.config.x.ai.reasoning_effort_for.call(:requirements_generation)
    assert_equal "medium", Rails.application.config.x.ai.reasoning_effort_for.call(:additional_milestone)
  end

  test "project plan generation records a successful project-scoped use" do
    project = projects(:public_website)
    client = FakeClient.new({
      "project_title" => "Website Launch",
      "milestones" => [ { "name" => "Design approved", "items" => [ { "name" => "Approve mobile layouts" } ] } ]
    }, 0)

    plan = Ai::GenerateProjectPlan.new(project: project, user: users(:one), requirements: "Refresh the site", client: client).call

    assert_equal "Website Launch", plan[:project_title]
    assert_equal "Design approved", plan[:milestones].first[:name]
    generation = project.ai_generations.last
    assert generation.succeeded?
    assert generation.project_plan?
    assert_equal users(:one), generation.user
    assert_equal "resp_test", generation.provider_response_id
  end

  test "project plan generation accepts an uploaded PDF without typed requirements" do
    project = projects(:public_website)
    project.resources.attach(
      io: File.open(Rails.root.join("test/fixtures/files/project-requirements.pdf")),
      filename: "project-requirements.pdf",
      content_type: "application/pdf"
    )
    document = project.resources.attachments.last
    client = CapturingClient.new({
      "project_title" => nil,
      "milestones" => [ { "name" => "Requirements approved", "items" => [] } ]
    })

    Ai::GenerateProjectPlan.new(project: project, user: users(:one), requirements: "", document: document, client: client).call

    file_input, text_input = client.input.first.fetch(:content)
    assert_equal "input_file", file_input.fetch(:type)
    assert_equal "project-requirements.pdf", file_input.fetch(:filename)
    assert_match(/\Adata:application\/pdf;base64,/, file_input.fetch(:file_data))
    assert_equal "input_text", text_input.fetch(:type)
    assert_includes text_input.fetch(:text), project.name
  end

  test "project plan generation accepts an image without typed requirements" do
    project = users(:one).projects.create!(name: "Visual project plan", project_kind: :personal_project)
    project.resources.attach(
      io: File.open(Rails.root.join("public/icon.png")), filename: "product-screen.png", content_type: "image/png"
    )
    image = project.resources.attachments.last
    client = CapturingClient.new({
      "project_title" => nil,
      "milestones" => [ { "name" => "Visible experience", "items" => [ { "name" => "Build the visible interface", "source_item_ids" => [] } ] } ]
    })

    Ai::GenerateProjectPlan.new(project: project, user: users(:one), requirements: "", document: image, client: client).call

    image_input, text_input = client.input.first.fetch(:content)
    assert_equal "input_image", image_input.fetch(:type)
    assert_match(/\Adata:image\/png;base64,/, image_input.fetch(:image_url))
    assert_equal "high", image_input.fetch(:detail)
    assert_equal "input_text", text_input.fetch(:type)
    assert_match(/Images are visual planning sources/, client.instructions)
  end

  test "project plan reuses cached PDF text instead of encoding the file again" do
    project = projects(:public_website)
    project.resources.attach(
      io: StringIO.new("placeholder pdf bytes"),
      filename: "cached-requirements.pdf",
      content_type: "application/pdf"
    )
    document = project.resources.attachments.last
    extracted_text = "Teams can collect feedback and organize it into themes."
    document.blob.update!(metadata: document.blob.metadata.merge(
      Ai::ExtractDocumentText::CACHE_VERSION_KEY => Ai::ExtractDocumentText::CACHE_VERSION,
      Ai::ExtractDocumentText::CACHE_TEXT_KEY => extracted_text
    ))
    client = CapturingClient.new({
      "project_title" => nil,
      "milestones" => [ { "name" => "Feedback organized", "items" => [] } ]
    })

    Ai::GenerateProjectPlan.new(project: project, user: users(:one), requirements: "", document: document, client: client).call

    assert_kind_of String, client.input
    assert_includes client.input, extracted_text
    assert_not_includes client.input, "base64"
    generation = project.ai_generations.last
    assert_equal extracted_text.length, generation.extracted_text_characters
    assert_equal document.blob.byte_size, generation.document_bytes
    assert_equal [ document.id ], generation.source_document_ids
  end

  test "project plan prompt favors concise outcomes without inventing implementation details" do
    project = projects(:public_website)
    client = CapturingClient.new({
      "project_title" => nil,
      "milestones" => [ { "name" => "Launch ready", "items" => [ { "name" => "Validate launch-critical workflows" } ] } ]
    })

    Ai::GenerateProjectPlan.new(project: project, user: users(:one), requirements: "Plan a SaaS MVP", client: client).call

    assert_match(/experienced product builder/, client.instructions)
    assert_match(/Project resources are evidence.*not content to summarize/m, client.instructions)
    assert_match(/what must be true for that project to exist and work end to end/, client.instructions)
    assert_match(/roughly 5–7 major milestones and twenty, thirty, or more meaningful items/, client.instructions)
    assert_match(/Keep genuinely small projects small/, client.instructions)
    assert_match(/Complete on creation\. Conservative on update/, client.instructions)
    assert_match(/smallest meaningful delta/, client.instructions)
    assert_match(/Do not mirror requirements sections, convert each CSV row into a task/, client.instructions)
    assert_match(/Do not assume technologies, vendors, architecture, integrations/, client.instructions)
    assert_match(/final readiness gate only for genuine launch criteria/, client.instructions)
    assert_match(/if the user completed every milestone and item.*reasonably exist and work/m, client.instructions)
    assert_match(/project title and each milestone title between 1 and 120 characters/, client.instructions)
    assert_match(/milestone item between 1 and 160 characters/, client.instructions)

    project_title_schema = client.schema.dig(:properties, :project_title, :anyOf).first
    milestone_schema = client.schema.dig(:properties, :milestones, :items)
    assert_equal Ai::GenerateProjectPlan::TITLE_PATTERN, project_title_schema.fetch(:pattern)
    assert_equal Ai::GenerateProjectPlan::TITLE_PATTERN, milestone_schema.dig(:properties, :name, :pattern)
    assert_equal Ai::GenerateProjectPlan::ITEM_PATTERN, milestone_schema.dig(:properties, :items, :items, :properties, :name, :pattern)
    assert_equal Ai::GenerateProjectPlan::MAX_OUTPUT_TOKENS, client.max_output_tokens
  end

  test "successful generation stores provider performance and usage metrics" do
    project = projects(:public_website)
    payload = { "project_title" => nil, "milestones" => [ { "name" => "Launch", "items" => [] } ] }
    client = Object.new
    client.define_singleton_method(:generate) do |**|
      Ai::Client::Result.new(
        data: payload,
        response_id: "resp_metrics",
        request_id: "req_metrics",
        model: "gpt-5-mini-2025-08-07",
        usage: { "input_tokens" => 120, "output_tokens" => 80, "total_tokens" => 200 },
        elapsed_ms: 1_234
      )
    end

    Ai::GenerateProjectPlan.new(project: project, user: users(:one), requirements: "Launch", client: client).call

    generation = project.ai_generations.last
    assert_equal "resp_metrics", generation.provider_response_id
    assert_equal "req_metrics", generation.provider_request_id
    assert_equal "gpt-5-mini-2025-08-07", generation.model
    assert_equal 1_234, generation.openai_elapsed_ms
    assert_equal 120, generation.input_tokens
    assert_equal 80, generation.output_tokens
    assert_equal 200, generation.total_tokens
  end

  test "milestone proposal prompt folds cross-cutting work into relevant milestones" do
    project = projects(:public_website)
    note = project.project_notes.create!(user: users(:one), body: "Add loading, empty, and error states")
    client = CapturingClient.new({
      "actionable_note_items" => [ { "id" => 1, "note_index" => 1, "text" => "Add loading, empty, and error states" } ],
      "existing_milestone_suggestions" => [
        { "milestone_id" => milestones(:setup).id, "items" => [ { "name" => "Add loading, empty, and error states", "source_item_ids" => [ 1 ] } ] }
      ],
      "new_milestones" => [],
      "already_represented" => []
    })

    Ai::GenerateMilestoneProposal.new(project: project, user: users(:one), notes: [ note ], client: client).call

    assert_equal [ note.id ], project.ai_generations.last.source_note_ids

    assert_match(/Build unified_work_items before creating milestones/, client.instructions)
    assert_match(/path from the project's current state to the project described/, client.instructions)
    assert_match(/Decompose a broad requirement into the independently completable outcome-level capabilities/, client.instructions)
    assert_match(/One broad evidence section may therefore support several unified items/, client.instructions)
    assert_match(/Infer necessary outcome-level work strongly implied by confirmed context/, client.instructions)
    assert_match(/Reconcile the same requirement repeated across goals, workflows, must-haves, and completion criteria/, client.instructions)
    assert_match(/related but independently completable outcomes/, client.instructions)
    assert_match(/substantial project may naturally require twenty, thirty, or more meaningful items/, client.instructions)
    assert_match(/genuinely simple project should remain small/, client.instructions)
    assert_match(/Structured CSV current state controls operational facts/, client.instructions)
    assert_match(/Project notes may contain newer decisions, deferments, priority changes/, client.instructions)
    assert_match(/Images are supporting visual evidence/, client.instructions)
    assert_match(/roughly 5–7 major milestones.*guides, not quotas/, client.instructions)
    assert_match(/derive an execution narrative from the project's current completion state/, client.instructions)
    assert_match(/Each milestone must describe a product or customer outcome/, client.instructions)
    assert_match(/earliest milestone containing unfinished work is the current focus/, client.instructions)
    assert_match(/Never create catch-all milestones/, client.instructions)
    assert_match(/launch testing, security, data-isolation gates/, client.instructions)
    assert_match(/Every unified work item except state=context must be accounted for exactly once/, client.instructions)
    assert_match(/exact supplied milestone ID and milestone item ID/, client.instructions)
    assert_match(/milestone titles between 1 and 120 characters/, client.instructions)
    assert_match(/milestone items between 1 and 160 characters/, client.instructions)
    assert_match(/whether completing every milestone item.*would reasonably realize the project/m, client.instructions)
    assert_match(/Roadmap size must follow meaningful work, not a target count/, client.instructions)
    assert_match(/schema changes, endpoints, components, style edits, or particular unit tests/, client.instructions)

    existing_schema = client.schema.dig(:properties, :existing_milestone_suggestions, :items)
    new_schema = client.schema.dig(:properties, :new_milestones, :items)
    assert_equal %w[unified_work_items existing_milestone_suggestions new_milestones already_represented deferred_work_items unclassified_work_items], client.schema.fetch(:required)
    assert_equal 1, existing_schema.dig(:properties, :items, :items, :properties, :unified_work_item_ids, :minItems)
    assert_equal Ai::GenerateMilestoneProposal::ITEM_PATTERN, existing_schema.dig(:properties, :items, :items, :properties, :name, :pattern)
    assert_equal Ai::GenerateMilestoneProposal::TITLE_PATTERN, new_schema.dig(:properties, :name, :pattern)
    assert_equal Ai::GenerateMilestoneProposal::ITEM_PATTERN, new_schema.dig(:properties, :items, :items, :properties, :name, :pattern)
    assert_equal Ai::GenerateMilestoneProposal::MAX_OUTPUT_TOKENS, client.max_output_tokens
  end

  test "milestone proposal designs outcomes in a separate synthesis pass before assigning work" do
    project = users(:one).projects.create!(name: "Two-stage roadmap", project_kind: :personal_project)
    project.resources.attach(
      io: StringIO.new(<<~CSV), filename: "work.csv", content_type: "text/csv"
        Summary,Status
        Authentication,Done
        Capture feedback,In Progress
        Insights dashboard,To Do
        Team comments,To Do
        Subscription checkout,To Do
        Automated launch tests,To Do
      CSV
    )
    csv = project.resources.attachments.last
    first_payload = {
      "unified_work_items" => [
        { "id" => 1, "name" => "Authentication", "state" => "completed", "priority" => "high", "source_evidence_ids" => [ 1 ] },
        { "id" => 2, "name" => "Capture feedback", "state" => "in_progress", "priority" => "high", "source_evidence_ids" => [ 2 ] },
        { "id" => 3, "name" => "Insights dashboard", "state" => "planned", "priority" => "normal", "source_evidence_ids" => [ 3 ] },
        { "id" => 4, "name" => "Team comments", "state" => "planned", "priority" => "normal", "source_evidence_ids" => [ 4 ] },
        { "id" => 5, "name" => "Subscription checkout", "state" => "planned", "priority" => "normal", "source_evidence_ids" => [ 5 ] },
        { "id" => 6, "name" => "Automated launch tests", "state" => "planned", "priority" => "critical", "source_evidence_ids" => [ 6 ] }
      ],
      "existing_milestone_suggestions" => [],
      "new_milestones" => [
        { "name" => "Draft work", "items" => (1..6).map { |id| { "name" => "Work #{id}", "unified_work_item_ids" => [ id ] } } }
      ],
      "already_represented" => [], "deferred_work_items" => [], "unclassified_work_items" => []
    }
    second_payload = {
      "outcomes" => [
        [ "Account access works", "Users can securely access the product.", 1 ],
        [ "Feedback workflow works", "Users can capture feedback.", 2 ],
        [ "Feedback becomes actionable", "Teams can understand feedback patterns.", 3 ],
        [ "Teams collaborate on feedback", "Teams can discuss feedback together.", 4 ],
        [ "MVP passes launch gates", "The product meets its final launch criteria.", 6 ],
        [ "Customers can subscribe", "Customers can purchase the required plan.", 5 ]
      ].map do |name, outcome, id|
        { "name" => name, "outcome" => outcome, "existing_milestone_id" => nil,
          "items" => [ { "name" => id == 1 ? "Authentication and deferred bulk tagging" : first_payload["unified_work_items"][id - 1]["name"], "unified_work_item_ids" => [ id ] } ] }
      end,
      "already_represented" => []
    }
    audit_payload = { "unified_work_items" => first_payload["unified_work_items"], "completeness_checks" => [] }
    client = SequenceClient.new([ first_payload, audit_payload, second_payload ])

    proposal = Ai::GenerateMilestoneProposal.new(
      project: project, user: users(:one), notes: [], documents: [ csv ], client: client
    ).call

    assert_equal 3, client.calls.length
    audit = client.calls.second
    synthesis = client.calls.third
    assert_match(/completeness-audit stage/, audit.fetch(:instructions))
    assert_match(/if all unfinished audited items were completed/, audit.fetch(:instructions))
    assert_match(/Unresolved open questions are uncertainty, not confirmed project scope/, audit.fetch(:instructions))
    assert_equal %w[unified_work_items completeness_checks], audit.fetch(:schema).fetch(:required)
    assert_match(/Build completeness_checks for every confirmed outcome, workflow, and completion criterion/, audit.fetch(:instructions))
    assert_includes audit.fetch(:input), '"source_evidence"'
    assert_match(/STAGE 1 — IDENTIFY OUTCOMES/, synthesis.fetch(:instructions))
    assert_match(/STAGE 2 — ASSIGN WORK/, synthesis.fetch(:instructions))
    assert_match(/STAGE 3 — COMPLETENESS PASS/, synthesis.fetch(:instructions))
    assert_equal %w[outcomes already_represented], synthesis.fetch(:schema).fetch(:required)
    assert_equal 1, synthesis.dig(:schema, :properties, :outcomes, :items, :properties, :items, :items, :properties, :unified_work_item_ids, :maxItems)
    assert_includes synthesis.fetch(:input), '"state": "completed"'
    assert_includes synthesis.fetch(:input), '"unified_work"'
    assert_not_includes synthesis.fetch(:input), "draft_roadmap"
    assert_match(/Every outcome name must be unique/, synthesis.fetch(:instructions))
    assert_match(/preserve each audited unified work item as its own deliverable/, synthesis.fetch(:instructions))
    assert_match(/never combine multiple audited IDs into one checkbox/, synthesis.fetch(:instructions))
    assert_match(/Stay between high-level strategy and issue-tracker tickets/, synthesis.fetch(:instructions))
    assert_match(/would the project described by the unified work reasonably be realized/, synthesis.fetch(:instructions))
    assert_equal [ "Complete subscription and billing management", "Pass launch readiness gates" ], proposal[:new_milestones].last(2).pluck(:name)
    assert_equal 1, proposal[:new_milestones].first[:items].count { |item| item[:completed] }
    assert_equal "Authentication", proposal[:new_milestones].first[:items].first[:name]
    generation = project.ai_generations.last
    assert_equal "resp_3", generation.provider_response_id
    assert_equal 30, generation.input_tokens
    assert_equal 15, generation.output_tokens
    assert_equal 45, generation.total_tokens
    assert_equal 60, generation.openai_elapsed_ms
  end

  test "multisource proposal unifies PDF CSV note and image evidence before roadmap synthesis" do
    project = users(:one).projects.create!(name: "SignalNest unified", project_kind: :personal_project)
    note = project.project_notes.create!(user: users(:one), body: "Dark mode later, not important for MVP")
    project.resources.attach(io: StringIO.new("pdf"), filename: "requirements.pdf", content_type: "application/pdf")
    pdf = project.resources.attachments.last
    pdf.blob.update!(metadata: pdf.blob.metadata.merge(
      Ai::ExtractDocumentText::CACHE_VERSION_KEY => Ai::ExtractDocumentText::CACHE_VERSION,
      Ai::ExtractDocumentText::CACHE_TEXT_KEY => "Authentication and email verification are required. The insights dashboard must be launch ready with security tests."
    ))
    project.resources.attach(
      io: StringIO.new("Summary,Status\nEmail/password authentication,Done\nWorkspace invitations,In Review"),
      filename: "work.csv", content_type: "text/csv"
    )
    csv = project.resources.attachments.last
    project.resources.attach(io: File.open(Rails.root.join("public/icon.png")), filename: "dashboard.png", content_type: "image/png")
    image = project.resources.attachments.last
    client = CapturingClient.new({
      "unified_work_items" => [
        { "id" => 1, "name" => "Email/password authentication", "state" => "completed", "priority" => "high", "source_evidence_ids" => [ 2, 5 ] },
        { "id" => 2, "name" => "Workspace invitations", "state" => "in_review", "priority" => "high", "source_evidence_ids" => [ 6 ] },
        { "id" => 3, "name" => "Email verification", "state" => "planned", "priority" => "high", "source_evidence_ids" => [ 3 ] },
        { "id" => 4, "name" => "Insights dashboard experience", "state" => "planned", "priority" => "normal", "source_evidence_ids" => [ 4, 7 ] },
        { "id" => 5, "name" => "Dark mode", "state" => "deferred", "priority" => "deferred", "source_evidence_ids" => [ 1 ] },
        { "id" => 6, "name" => "Automated security and core-workflow launch tests", "state" => "planned", "priority" => "critical", "source_evidence_ids" => [ 4 ] }
      ],
      "existing_milestone_suggestions" => [],
      "new_milestones" => [
        { "name" => "Secure team access", "items" => [
          { "name" => "Email/password authentication", "unified_work_item_ids" => [ 1 ] },
          { "name" => "Workspace invitations", "unified_work_item_ids" => [ 2 ] },
          { "name" => "Verify account email addresses", "unified_work_item_ids" => [ 3 ] }
        ] },
        { "name" => "Actionable product insights", "items" => [
          { "name" => "Deliver the insights dashboard experience", "unified_work_item_ids" => [ 4 ] }
        ] },
        { "name" => "Trusted launch readiness", "items" => [
          { "name" => "Pass automated core-workflow and security tests", "unified_work_item_ids" => [ 6 ] }
        ] }
      ],
      "already_represented" => [],
      "deferred_work_items" => [ { "unified_work_item_ids" => [ 5 ], "reason" => "Explicitly deferred until after MVP" } ],
      "unclassified_work_items" => []
    })

    proposal = Ai::GenerateMilestoneProposal.new(
      project: project, user: users(:one), notes: [ note ], documents: [ pdf, csv, image ], client: client
    ).call

    assert_kind_of Array, client.input
    content = client.input.first.fetch(:content)
    image_input = content.find { |entry| entry[:type] == "input_image" }
    assert_match(/\Adata:image\/png;base64,/, image_input.fetch(:image_url))
    text_input = content.find { |entry| entry[:type] == "input_text" }.fetch(:text)
    assert_includes text_input, "structured current work state"
    assert_includes text_input, "supporting visual evidence only"

    authentication = proposal[:new_milestones].flat_map { |milestone| milestone[:items] }.find { |item| item[:name] == "Email/password authentication" }
    assert authentication[:completed]
    assert_equal %w[requirements.pdf work.csv], authentication[:source_references].pluck(:filename)
    assert_equal "Done", authentication[:source_references].find { |source| source[:filename] == "work.csv" }[:imported_status]
    invitation = proposal[:new_milestones].flat_map { |milestone| milestone[:items] }.find { |item| item[:name] == "Workspace invitations" }
    assert_not invitation[:completed]
    assert_equal "In Review", invitation[:source_references].find { |source| source[:filename] == "work.csv" }[:imported_status]
    dashboard = proposal[:new_milestones].flat_map { |milestone| milestone[:items] }.find { |item| item[:name].include?("insights dashboard") }
    assert_includes dashboard[:source_references].pluck(:source_kind), "image"
    assert_equal [ "Dark mode" ], proposal[:deferred_work_items].pluck(:name)
    assert_empty proposal[:unclassified_work_items]
    assert_equal 3, proposal[:new_milestones].size

    Ai::ApplyMilestoneProposal.new(project: project, proposal: proposal).call
    applied_authentication = project.milestones.joins(:milestone_items).flat_map(&:milestone_items).find { |item| item.name == "Email/password authentication" }
    assert_predicate applied_authentication, :completed?
    assert_equal 2, applied_authentication.source_references.size
  end

  test "structured parent rows provide context without becoming duplicate deliverables" do
    project = users(:one).projects.create!(name: "Existing roadmap reconciliation", project_kind: :personal_project)
    project.resources.attach(
      io: StringIO.new(<<~CSV), filename: "existing-work.csv", content_type: "text/csv"
        Title,Key,Type,Status,Priority,Labels,Parent Key,Parent Title,Description
        Build secure sign in,WORK-2,Story,Done,High,access,WORK-1,Account access,People can sign in with their account.
        Recover account access,WORK-3,Story,To Do,Medium,access,WORK-1,Account access,People can recover access securely.
        Account access,WORK-1,Epic,In Progress,Highest,access,,,Coordinate the account access outcome.
      CSV
    )
    document = project.resources.attachments.last
    client = CapturingClient.new({
      "unified_work_items" => [
        { "id" => 1, "name" => "Build secure sign in", "state" => "completed", "priority" => "high", "source_evidence_ids" => [ 1 ] },
        { "id" => 2, "name" => "Recover account access", "state" => "planned", "priority" => "normal", "source_evidence_ids" => [ 2 ] },
        { "id" => 3, "name" => "Account access", "state" => "in_progress", "priority" => "high", "source_evidence_ids" => [ 3 ] }
      ],
      "existing_milestone_suggestions" => [],
      "new_milestones" => [
        { "name" => "Account access", "items" => [
          { "name" => "Build secure sign in", "unified_work_item_ids" => [ 1 ] },
          { "name" => "Recover account access", "unified_work_item_ids" => [ 2 ] },
          { "name" => "Account access", "unified_work_item_ids" => [ 3 ] }
        ] }
      ],
      "already_represented" => [],
      "deferred_work_items" => [],
      "unclassified_work_items" => []
    })

    proposal = Ai::GenerateMilestoneProposal.new(
      project: project, user: users(:one), notes: [], documents: [ document ], client: client
    ).call

    items = proposal[:new_milestones].sole[:items]
    assert_equal [ "Build secure sign in", "Recover account access" ], items.pluck(:name)
    assert items.first[:completed]
    assert_equal "High", items.first[:source_references].sole[:priority]
    assert_equal [ "access" ], items.first[:source_references].sole[:labels]
    text_input = client.input
    assert_includes text_input, "container: true"
    assert_includes text_input, "use as hierarchy/context"
  end

  test "realistic mixed structured evidence fits the milestone proposal context budget" do
    project = users(:one).projects.create!(name: "Mixed source planning", project_kind: :personal_project)
    note = project.project_notes.create!(user: users(:one), body: "Keep the existing roadmap and incorporate current work state.")
    rows = 45.times.map do |index|
      "Work item #{index},WORK-#{index},To Do,High,#{'Useful structured description. ' * 8}"
    end
    project.resources.attach(
      io: StringIO.new(([ "Title,Key,Status,Priority,Description" ] + rows).join("\n")),
      filename: "existing-work.csv", content_type: "text/csv"
    )
    csv = project.resources.attachments.last
    project.resources.attach(io: StringIO.new("cached"), filename: "requirements.pdf", content_type: "application/pdf")
    pdf = project.resources.attachments.last
    pdf.blob.update!(metadata: pdf.blob.metadata.merge(
      Ai::ExtractDocumentText::CACHE_VERSION_KEY => Ai::ExtractDocumentText::CACHE_VERSION,
      Ai::ExtractDocumentText::CACHE_TEXT_KEY => ("requirement context " * 700)
    ))
    generator = Ai::GenerateMilestoneProposal.new(
      project: project, user: users(:one), notes: [ note ], documents: [ pdf, csv ], client: FakeClient.new({}, 0)
    )

    context = generator.send(:build_sources_context)

    assert_operator context.length, :>, 30_000
    assert_operator context.length, :<=, Ai::GenerateMilestoneProposal::MAX_NOTES_CONTEXT_LENGTH
  end

  test "image-only milestone proposal treats visible capabilities as planned work" do
    project = users(:one).projects.create!(name: "Visual brief", project_kind: :personal_project)
    project.resources.attach(
      io: File.open(Rails.root.join("public/icon.png")), filename: "dashboard-reference.png", content_type: "image/png"
    )
    image = project.resources.attachments.last
    client = CapturingClient.new({
      "unified_work_items" => [
        { "id" => 1, "name" => "Build the visible dashboard navigation", "state" => "planned", "priority" => "normal", "source_evidence_ids" => [ 1 ] }
      ],
      "existing_milestone_suggestions" => [],
      "new_milestones" => [
        { "name" => "Dashboard experience", "items" => [
          { "name" => "Build the visible dashboard navigation", "unified_work_item_ids" => [ 1 ] }
        ] }
      ],
      "already_represented" => [],
      "deferred_work_items" => [],
      "unclassified_work_items" => []
    })

    proposal = Ai::GenerateMilestoneProposal.new(
      project: project, user: users(:one), notes: [], documents: [ image ], client: client
    ).call

    text_input = client.input.first.fetch(:content).find { |entry| entry[:type] == "input_text" }.fetch(:text)
    assert_includes text_input, "primary visual planning input"
    assert_includes text_input, "Treat visible screens, controls, states, and workflows as planning intent"
    assert_match(/When every selected source is an image, treat the images as primary visual planning input/, client.instructions)
    assert_equal [ "Build the visible dashboard navigation" ], proposal[:new_milestones].sole[:items].pluck(:name)
  end

  test "unplaced structured work follows nearby rows into an established outcome instead of a catch-all" do
    project = users(:one).projects.create!(name: "Structured placement", project_kind: :personal_project)
    project.resources.attach(
      io: StringIO.new("Summary,Status\nEmail/password authentication,Done\nPassword reset,Done\nWorkspace invitations,In Review"),
      filename: "work.csv", content_type: "text/csv"
    )
    csv = project.resources.attachments.last
    client = CapturingClient.new({
      "unified_work_items" => [
        { "id" => 1, "name" => "Email/password authentication", "state" => "completed", "priority" => "high", "source_evidence_ids" => [ 1 ] },
        { "id" => 2, "name" => "Password reset", "state" => "completed", "priority" => "high", "source_evidence_ids" => [ 2 ] },
        { "id" => 3, "name" => "Workspace invitations", "state" => "in_review", "priority" => "high", "source_evidence_ids" => [ 3 ] }
      ],
      "existing_milestone_suggestions" => [],
      "new_milestones" => [
        { "name" => "Miscellaneous", "items" => [
          { "name" => "Workspace invitations", "unified_work_item_ids" => [ 3 ] }
        ] }
      ],
      "already_represented" => [],
      "deferred_work_items" => [
        { "unified_work_item_ids" => [ 1, 2 ], "reason" => "Already done" }
      ],
      "unclassified_work_items" => []
    })

    proposal = Ai::GenerateMilestoneProposal.new(
      project: project, user: users(:one), notes: [], documents: [ csv ], client: client
    ).call

    assert_equal 3, proposal[:new_milestones].sole[:items].size
    assert_equal "Secure account and workspace access", proposal[:new_milestones].sole[:name]
    assert_equal 2, proposal[:new_milestones].sole[:items].count { |item| item[:completed] }
    assert_empty proposal[:deferred_work_items]
    assert_empty proposal[:unclassified_work_items]
  end

  test "unplaced structured work remains unclassified when no outcome groups exist" do
    project = users(:one).projects.create!(name: "No placement candidates", project_kind: :personal_project)
    project.resources.attach(
      io: StringIO.new("Summary,Status\nUnassigned import row,To Do"),
      filename: "work.csv", content_type: "text/csv"
    )
    csv = project.resources.attachments.last
    client = CapturingClient.new({
      "unified_work_items" => [
        { "id" => 1, "name" => "Unassigned import row", "state" => "planned", "priority" => "normal", "source_evidence_ids" => [ 1 ] }
      ],
      "existing_milestone_suggestions" => [],
      "new_milestones" => [],
      "already_represented" => [],
      "deferred_work_items" => [],
      "unclassified_work_items" => []
    })

    proposal = Ai::GenerateMilestoneProposal.new(
      project: project, user: users(:one), notes: [], documents: [ csv ], client: client
    ).call

    assert_empty proposal[:new_milestones]
    assert_equal [ "Unassigned import row" ], proposal[:unclassified_work_items].pluck(:name)
  end

  test "cross-cutting release work moves out of commercial and security outcomes" do
    service = Ai::GenerateMilestoneProposal.new(
      project: projects(:public_website), user: users(:one), notes: [], client: CapturingClient.new({})
    )
    data = {
      "new_milestones" => [
        { "name" => "Subscription billing", "items" => [
          { "name" => "Build checkout" }, { "name" => "Fix mobile navigation spacing" }, { "name" => "Improve empty states" }
        ] },
        { "name" => "Security and compliance", "items" => [
          { "name" => "Verify data isolation" }, { "name" => "Setup S3 for uploads" }, { "name" => "Update favicon" }
        ] },
        { "name" => "Reliable launch readiness", "items" => [ { "name" => "Production monitoring" } ] }
      ]
    }

    service.send(:move_cross_cutting_release_work!, data)

    assert_equal [ "Build checkout" ], data["new_milestones"][0]["items"].pluck("name")
    assert_equal [ "Verify data isolation" ], data["new_milestones"][1]["items"].pluck("name")
    assert_equal 5, data["new_milestones"][2]["items"].size
  end

  test "outcome reconciliation merges access groups and separates feedback from insights" do
    service = Ai::GenerateMilestoneProposal.new(
      project: projects(:public_website), user: users(:one), notes: [], client: CapturingClient.new({})
    )
    data = {
      "unified_work_items" => [
        { "id" => 1, "name" => "Email authentication" },
        { "id" => 2, "name" => "Workspace invitations" },
        { "id" => 3, "name" => "Theme status dashboard" },
        { "id" => 4, "name" => "Clear feedback filters" }
      ],
      "new_milestones" => [
        { "name" => "Workspace membership", "items" => [
          { "name" => "Workspace invitations", "unified_work_item_ids" => [ 2 ] },
          { "name" => "Clear feedback filters", "unified_work_item_ids" => [ 4 ] }
        ] },
        { "name" => "Authentication and account access", "items" => [
          { "name" => "Email authentication", "unified_work_item_ids" => [ 1 ] }
        ] },
        { "name" => "Feedback capture and management", "items" => [
          { "name" => "Theme status dashboard", "unified_work_item_ids" => [ 3 ] }
        ] }
      ],
      "unclassified_work_items" => []
    }

    service.send(:realign_outcome_items!, data)

    assert_equal 1, data["new_milestones"].count { |group| group["name"].match?(/account and workspace access/) }
    assert_equal [ "Clear feedback filters" ], data["new_milestones"].find { |group| group["name"].match?(/Feedback capture/) }["items"].pluck("name")
    assert_equal [ "Theme status dashboard" ], data["new_milestones"].find { |group| group["name"].match?(/themes and actionable insights/) }["items"].pluck("name")
  end

  test "release overflow becomes a coherent polish outcome before the final launch gate" do
    service = Ai::GenerateMilestoneProposal.new(
      project: projects(:public_website), user: users(:one), notes: [], client: CapturingClient.new({})
    )
    launch_items = 7.times.map { |index| { "name" => "Launch criterion #{index}" } } + [ { "name" => "Update favicon" } ]
    data = {
      "unified_work_items" => [], "unclassified_work_items" => [],
      "new_milestones" => [
        { "name" => "Security and compliance", "items" => [ { "name" => "Setup S3 for uploads" }, { "name" => "Add privacy policy links" } ] },
        { "name" => "Final launch readiness", "items" => launch_items }
      ]
    }

    service.send(:move_cross_cutting_release_work!, data)

    polish = data["new_milestones"].find { |group| group["name"].match?(/release polish/) }
    assert_equal [ "Add privacy policy links", "Setup S3 for uploads", "Update favicon" ], polish["items"].pluck("name").sort
    assert_equal 7, data["new_milestones"].last["items"].size
  end

  test "mobile feedback usability folds into feedback management instead of becoming a one-item milestone" do
    service = Ai::GenerateMilestoneProposal.new(
      project: projects(:public_website), user: users(:one), notes: [], client: CapturingClient.new({})
    )
    groups = [
      { name: "Capture and manage feedback", items: [
        { name: "Search and filter feedback" },
        { name: "Theme status tooltip" }
      ] },
      { name: "Insight and customer context", items: [
        { name: "Build customer profile page" },
        { name: "Build insights overview dashboard" }
      ] },
      { name: "Mobile and usability improvements", items: [
        { name: "Improve mobile feedback filter usability" }
      ] }
    ]

    service.send(:realign_normalized_outcomes!, groups)

    assert_equal 3, groups.size
    assert_equal [ "Search and filter feedback", "Improve mobile feedback filter usability" ],
      groups.find { |group| group[:name].match?(/Capture and manage feedback/) }[:items].pluck(:name)
    assert_equal [ "Theme status tooltip", "Build insights overview dashboard" ],
      groups.find { |group| group[:name].match?(/themes and actionable insights/) }[:items].pluck(:name)
    assert_equal [ "Build customer profile page" ],
      groups.find { |group| group[:name].match?(/Insight and customer context/) }[:items].pluck(:name)
  end

  test "normalized outcome reconciliation keeps final launch gates together" do
    service = Ai::GenerateMilestoneProposal.new(
      project: projects(:public_website), user: users(:one), notes: [], client: CapturingClient.new({})
    )
    groups = [
      { name: "Workspace access", items: [
        { name: "Workspace data isolation" },
        { name: "Email verification" }
      ] },
      { name: "Final launch readiness", items: [
        { name: "Production monitoring" }
      ] }
    ]

    service.send(:realign_normalized_outcomes!, groups)

    assert_equal [ "Email verification" ], groups.first[:items].pluck(:name)
    assert_equal [ "Production monitoring", "Workspace data isolation" ], groups.last[:items].pluck(:name)
  end

  test "normalized outcomes keep commercial readiness before the final launch gate" do
    service = Ai::GenerateMilestoneProposal.new(
      project: projects(:public_website), user: users(:one), notes: [], client: CapturingClient.new({})
    )
    groups = [
      { name: "Final launch readiness", items: [ { name: "Production monitoring" } ] },
      { name: "Customer profiles", items: [ { name: "Build customer profiles" } ] },
      { name: "Subscription and billing", items: [ { name: "Build checkout" } ] },
      { name: "Workspace access", items: [ { name: "Email verification" } ] }
    ]

    service.send(:order_normalized_outcomes!, groups)

    assert_equal [ "Workspace access", "Customer profiles", "Subscription and billing", "Final launch readiness" ],
      groups.pluck(:name)
  end

  test "compatible normalized launch evidence becomes one coherent gate without losing provenance" do
    service = Ai::GenerateMilestoneProposal.new(
      project: projects(:public_website), user: users(:one), notes: [], client: CapturingClient.new({})
    )
    groups = [
      { name: "Security and quality assurance", items: [
        { name: "Workspace data isolation", completed: false, source_references: [ { source_kind: "requirement", evidence_id: 1 } ] },
        { name: "Sensitive credential handling", completed: false, source_references: [ { source_kind: "requirement", evidence_id: 2 } ] },
        { name: "Audit logs for important actions", completed: false, source_references: [ { source_kind: "requirement", evidence_id: 3 } ] },
        { name: "Core workflows have automated test coverage", completed: false, source_references: [ { source_kind: "requirement", evidence_id: 4 } ] }
      ] },
      { name: "Final launch quality gates", items: [
        { name: "Test password reset before launch", completed: false, source_references: [ { source_kind: "note", note_id: 5 } ] },
        { name: "Test inviting and removing a member", completed: false, source_references: [ { source_kind: "note", note_id: 6 } ] },
        { name: "Production monitoring", completed: false, source_references: [ { source_kind: "requirement", evidence_id: 7 } ] }
      ] }
    ]

    service.send(:consolidate_normalized_outcomes!, groups)

    assert_equal [ "Pass launch readiness gates" ], groups.pluck(:name)
    assert_equal 3, groups.first[:items].size
    assert_equal 7, groups.first[:items].flat_map { |item| item[:source_references] }.size
    assert_includes groups.first[:items].pluck(:name),
      "Verify critical account and workspace workflows with automated launch coverage"
  end

  test "recognized normalized overflow returns to outcomes after consolidation frees capacity" do
    service = Ai::GenerateMilestoneProposal.new(
      project: projects(:public_website), user: users(:one), notes: [], client: CapturingClient.new({})
    )
    groups = [
      { name: "Customer profiles", items: [ { name: "Build customer profile", completed: false, source_references: [] } ] },
      { name: "Final launch readiness", items: [ { name: "Production monitoring", completed: false, source_references: [] } ] }
    ]
    unclassified = [
      { name: "Fix empty customer profile", state: "planned", source_references: [ { document_id: 1, row_number: 1 } ] },
      { name: "Improve empty states", state: "planned", source_references: [ { document_id: 1, row_number: 2 } ] },
      { name: "Setup S3 for uploads", state: "planned", source_references: [ { document_id: 1, row_number: 3 } ] }
    ]

    service.send(:place_normalized_unclassified!, groups, unclassified)

    assert_empty unclassified
    assert_equal 2, groups.first[:items].size
    assert_equal 2, groups.first[:items].last[:source_references].size
    assert_equal [ "Production monitoring", "Setup S3 for uploads" ], groups.last[:items].pluck(:name)
  end

  test "one unfinished structured identity keeps its canonical title despite broader supporting requirements" do
    project = users(:one).projects.create!(name: "Canonical structured title", project_kind: :personal_project)
    project.resources.attach(
      io: StringIO.new("Summary,Status\nBuild subscription checkout,In Progress"),
      filename: "work.csv", content_type: "text/csv"
    )
    csv = project.resources.attachments.last
    client = CapturingClient.new({
      "unified_work_items" => [
        { "id" => 1, "name" => "Checkout, status display, and cancellation updates", "state" => "in_progress", "priority" => "high", "source_evidence_ids" => [ 1 ] }
      ],
      "existing_milestone_suggestions" => [],
      "new_milestones" => [
        { "name" => "Subscription and billing", "items" => [
          { "name" => "Implement checkout, status display, and cancellation updates", "unified_work_item_ids" => [ 1 ] }
        ] }
      ],
      "already_represented" => [], "deferred_work_items" => [], "unclassified_work_items" => []
    })

    proposal = Ai::GenerateMilestoneProposal.new(
      project: project, user: users(:one), notes: [], documents: [ csv ], client: client
    ).call

    assert_equal [ "Build subscription checkout" ], proposal[:new_milestones].first[:items].pluck(:name)
    assert_equal [ "In Progress" ], proposal[:new_milestones].first[:items].first[:source_references].pluck(:imported_status)
  end

  test "outcome reconciliation creates a missing collaboration outcome" do
    service = Ai::GenerateMilestoneProposal.new(
      project: projects(:public_website), user: users(:one), notes: [], client: CapturingClient.new({})
    )
    data = {
      "unified_work_items" => [
        { "id" => 1, "name" => "Customer profile" },
        { "id" => 2, "name" => "Comments on feedback" }
      ],
      "new_milestones" => [
        { "name" => "Customer profile context", "items" => [
          { "name" => "Customer profile", "unified_work_item_ids" => [ 1 ] },
          { "name" => "Comments on feedback", "unified_work_item_ids" => [ 2 ] }
        ] }
      ],
      "unclassified_work_items" => []
    }

    service.send(:realign_outcome_items!, data)

    assert_equal [ "Customer profile" ], data["new_milestones"].first["items"].pluck("name")
    collaboration = data["new_milestones"].find { |group| group["name"].match?(/collaboration/) }
    assert_equal [ "Comments on feedback" ], collaboration["items"].pluck("name")
  end

  test "unknown evidence ids are replaced only by a strong real source match" do
    project = users(:one).projects.create!(name: "Evidence repair", project_kind: :personal_project)
    project.resources.attach(
      io: StringIO.new("Summary,Status\nBuild authentication,Done"),
      filename: "work.csv", content_type: "text/csv"
    )
    csv = project.resources.attachments.last
    client = CapturingClient.new({
      "unified_work_items" => [
        { "id" => 1, "name" => "Build authentication", "state" => "completed", "priority" => "high", "source_evidence_ids" => [ 999 ] }
      ],
      "existing_milestone_suggestions" => [],
      "new_milestones" => [
        { "name" => "Secure account access", "items" => [ { "name" => "Build authentication", "unified_work_item_ids" => [ 1 ] } ] }
      ],
      "already_represented" => [], "deferred_work_items" => [], "unclassified_work_items" => []
    })

    proposal = Ai::GenerateMilestoneProposal.new(
      project: project, user: users(:one), notes: [], documents: [ csv ], client: client
    ).call

    item = proposal[:new_milestones].sole[:items].sole
    assert item[:completed]
    assert_equal [ 2 ], item[:source_references].pluck(:row_number)
  end

  test "distinct completed CSV rows stay separate when the model combines them" do
    project = users(:one).projects.create!(name: "Distinct completed work", project_kind: :personal_project)
    project.resources.attach(io: StringIO.new("pdf"), filename: "requirements.pdf", content_type: "application/pdf")
    pdf = project.resources.attachments.last
    pdf.blob.update!(metadata: pdf.blob.metadata.merge(
      Ai::ExtractDocumentText::CACHE_VERSION_KEY => Ai::ExtractDocumentText::CACHE_VERSION,
      Ai::ExtractDocumentText::CACHE_TEXT_KEY => "Email verification should be supported."
    ))
    project.resources.attach(
      io: StringIO.new("Summary,Status\nBuild email and password authentication,Done\nAdd password reset flow,Done"),
      filename: "work.csv", content_type: "text/csv"
    )
    csv = project.resources.attachments.last
    client = CapturingClient.new({
      "unified_work_items" => [
        { "id" => 1, "name" => "Account access", "state" => "completed", "priority" => "high", "source_evidence_ids" => [ 2, 3 ] },
        { "id" => 2, "name" => "Email verification", "state" => "planned", "priority" => "high", "source_evidence_ids" => [ 1 ] }
      ],
      "existing_milestone_suggestions" => [],
      "new_milestones" => [
        { "name" => "Secure account access", "items" => [
          { "name" => "Authentication and password reset", "unified_work_item_ids" => [ 1 ] },
          { "name" => "Email verification", "unified_work_item_ids" => [ 2 ] }
        ] }
      ],
      "already_represented" => [],
      "deferred_work_items" => [],
      "unclassified_work_items" => []
    })

    proposal = Ai::GenerateMilestoneProposal.new(
      project: project, user: users(:one), notes: [], documents: [ pdf, csv ], client: client
    ).call
    items = proposal[:new_milestones].sole[:items]

    assert_equal [ "Add password reset flow", "Build email and password authentication", "Email verification" ], items.pluck(:name).sort
    assert_equal 2, items.count { |item| item[:completed] }
    assert_not items.find { |item| item[:name] == "Email verification" }[:completed]
    assert_equal [ 2 ], items.find { |item| item[:name] == "Build email and password authentication" }[:source_references].pluck(:row_number)
    assert_equal [ 3 ], items.find { |item| item[:name] == "Add password reset flow" }[:source_references].pluck(:row_number)
  end

  test "unfinished and deferred note decisions do not inherit completion from related Done CSV work" do
    project = users(:one).projects.create!(name: "Completion boundaries", project_kind: :personal_project)
    note = project.project_notes.create!(
      user: users(:one),
      body: "Bulk tagging later, not important for MVP.\n\nTest password reset flow before launch."
    )
    project.resources.attach(
      io: StringIO.new("Summary,Status\nAdd tags to feedback,Done\nAdd password reset flow,Done"),
      filename: "work.csv", content_type: "text/csv"
    )
    csv = project.resources.attachments.last
    client = CapturingClient.new({
      "unified_work_items" => [
        { "id" => 1, "name" => "Tags and bulk tagging", "state" => "completed", "priority" => "high", "source_evidence_ids" => [ 3 ] },
        { "id" => 2, "name" => "Add password reset flow", "state" => "deferred", "priority" => "critical", "source_evidence_ids" => [ 4 ] }
      ],
      "existing_milestone_suggestions" => [],
      "new_milestones" => [
        { "name" => "Teams capture trusted feedback", "items" => [
          { "name" => "Tags and bulk tagging", "unified_work_item_ids" => [ 1 ] },
          { "name" => "Test password reset before launch", "unified_work_item_ids" => [ 2 ] }
        ] }
      ],
      "already_represented" => [],
      "deferred_work_items" => [],
      "unclassified_work_items" => []
    })

    proposal = Ai::GenerateMilestoneProposal.new(
      project: project, user: users(:one), notes: [ note ], documents: [ csv ], client: client
    ).call
    roadmap_items = proposal[:new_milestones].flat_map { |milestone| milestone[:items] }

    tags = roadmap_items.find { |item| item[:name] == "Add tags to feedback" }
    assert tags[:completed]
    assert_equal [ "work.csv" ], tags[:source_references].pluck(:filename)
    reset = roadmap_items.find { |item| item[:name] == "Add password reset flow" }
    assert reset[:completed]
    assert_equal [ "work.csv" ], reset[:source_references].pluck(:filename)
    launch_test = roadmap_items.find { |item| !item[:completed] && item[:name].include?("Test password reset") }
    assert_not launch_test[:completed]
    assert_equal [ "Project note" ], launch_test[:source_references].pluck(:filename).map { |name| name.split(" · ").first }
    assert_equal [ "Bulk tagging later, not important for MVP." ], proposal[:deferred_work_items].pluck(:name)
  end

  test "duplicate unified work sharing one structured identity becomes one deliverable" do
    project = users(:one).projects.create!(name: "Duplicate model work", project_kind: :personal_project)
    project.resources.attach(
      io: StringIO.new("Summary,Status\nAdd search and filters,In Progress"),
      filename: "work.csv", content_type: "text/csv"
    )
    csv = project.resources.attachments.last
    client = CapturingClient.new({
      "unified_work_items" => [
        { "id" => 1, "name" => "Add search and filters", "state" => "in_progress", "priority" => "high", "source_evidence_ids" => [ 1 ] },
        { "id" => 2, "name" => "Search and filtering partially implemented", "state" => "in_progress", "priority" => "high", "source_evidence_ids" => [ 1 ] }
      ],
      "existing_milestone_suggestions" => [],
      "new_milestones" => [
        { "name" => "Teams find feedback quickly", "items" => [
          { "name" => "Add search and filters", "unified_work_item_ids" => [ 1 ] },
          { "name" => "Search and filtering partially implemented", "unified_work_item_ids" => [ 2 ] }
        ] }
      ],
      "already_represented" => [],
      "deferred_work_items" => [],
      "unclassified_work_items" => []
    })

    proposal = Ai::GenerateMilestoneProposal.new(
      project: project, user: users(:one), notes: [], documents: [ csv ], client: client
    ).call
    items = proposal[:new_milestones].sole[:items]

    assert_equal 1, items.length
    assert_equal [ 2 ], items.sole[:source_references].pluck(:row_number)
    assert_not items.sole[:completed]
  end

  test "one unified item containing Done and unfinished CSV rows preserves each row state" do
    project = users(:one).projects.create!(name: "Mixed structured state", project_kind: :personal_project)
    project.resources.attach(
      io: StringIO.new("Summary,Status\nAdd internal comments,Done\nAdd mentions,In Progress"),
      filename: "work.csv", content_type: "text/csv"
    )
    csv = project.resources.attachments.last
    client = CapturingClient.new({
      "unified_work_items" => [
        { "id" => 1, "name" => "Comments and mentions", "state" => "in_progress", "priority" => "high", "source_evidence_ids" => [ 1, 2 ] }
      ],
      "existing_milestone_suggestions" => [],
      "new_milestones" => [
        { "name" => "Teams collaborate on feedback", "items" => [
          { "name" => "Comments and mentions", "unified_work_item_ids" => [ 1 ] }
        ] }
      ],
      "already_represented" => [],
      "deferred_work_items" => [],
      "unclassified_work_items" => []
    })

    proposal = Ai::GenerateMilestoneProposal.new(
      project: project, user: users(:one), notes: [], documents: [ csv ], client: client
    ).call
    items = proposal[:new_milestones].flat_map { |milestone| milestone[:items] }.index_by { |item| item[:source_references].sole[:row_number] }

    assert items.fetch(2)[:completed]
    assert_not items.fetch(3)[:completed]
    assert_equal "Done", items.fetch(2)[:source_references].sole[:imported_status]
    assert_equal "In Progress", items.fetch(3)[:source_references].sole[:imported_status]
  end

  test "requirements documents become discrete evidence sections" do
    project = users(:one).projects.create!(name: "Requirement sections", project_kind: :personal_project)
    project.resources.attach(io: StringIO.new("pdf"), filename: "requirements.pdf", content_type: "application/pdf")
    pdf = project.resources.attachments.last
    pdf.blob.update!(metadata: pdf.blob.metadata.merge(
      Ai::ExtractDocumentText::CACHE_VERSION_KEY => Ai::ExtractDocumentText::CACHE_VERSION,
      Ai::ExtractDocumentText::CACHE_TEXT_KEY => "Account access\n\nEmail verification is required.\n\nCore workflows need automated tests."
    ))

    context = Ai::UnifiedProjectContext.new(notes: [], documents: [ pdf ])

    assert_equal 3, context.evidence.size
    assert_equal [ 1, 2, 3 ], context.evidence_ids
    assert_includes context.text, "requirement section: 3"
    assert_includes context.text, "Core workflows need automated tests."
  end

  test "milestone proposal recovers extracted actionable items omitted from the model's accounting" do
    project = projects(:public_website)
    note = project.project_notes.create!(user: users(:one), body: "Set up Loops\nSet up S3 storage\nFix billing alignment\nMaybe add dark mode")
    complete_payload = {
      "actionable_note_items" => [
        { "id" => 1, "note_index" => 1, "text" => "Set up Loops" },
        { "id" => 2, "note_index" => 1, "text" => "Set up S3 storage" },
        { "id" => 3, "note_index" => 1, "text" => "Fix billing alignment" },
        { "id" => 4, "note_index" => 1, "text" => "Maybe add dark mode" }
      ],
      "existing_milestone_suggestions" => [
        { "milestone_id" => milestones(:setup).id, "items" => [ { "name" => "Fix billing alignment", "source_item_ids" => [ 3 ] } ] }
      ],
      "new_milestones" => [
        { "name" => "General Improvements", "items" => [
          { "name" => "Set up Loops", "source_item_ids" => [ 1 ] },
          { "name" => "Set up S3 storage", "source_item_ids" => [ 2 ] },
          { "name" => "Consider adding dark mode later (tentative)", "source_item_ids" => [ 4 ] }
        ] }
      ],
      "already_represented" => []
    }

    proposal = Ai::GenerateMilestoneProposal.new(
      project: project,
      user: users(:one),
      notes: [ note ],
      client: FakeClient.new(complete_payload, 0)
    ).call

    assert_equal [ "Set up Loops", "Set up S3 storage", "Consider adding dark mode later (tentative)" ],
      proposal[:new_milestones].first[:items].pluck(:name)

    incomplete_payload = complete_payload.deep_dup
    incomplete_payload["new_milestones"].first["items"].last["source_item_ids"] = []

    recovered_proposal = Ai::GenerateMilestoneProposal.new(
      project: project,
      user: users(:one),
      notes: [ note ],
      client: FakeClient.new(incomplete_payload, 0)
    ).call

    assert_equal "Other actionable work", recovered_proposal[:new_milestones].last[:name]
    assert_equal [ "Maybe add dark mode" ], recovered_proposal[:new_milestones].last[:items].pluck(:name)
    assert project.ai_generations.last.succeeded?
  end

  test "milestone proposal accounts for notes already represented by existing work without a duplicate" do
    project = projects(:public_website)
    existing_item = milestones(:setup).milestone_items.first
    note = project.project_notes.create!(user: users(:one), body: existing_item.name)
    client = FakeClient.new({
      "actionable_note_items" => [ { "id" => 1, "note_index" => 1, "text" => existing_item.name } ],
      "existing_milestone_suggestions" => [],
      "new_milestones" => [],
      "already_represented" => [ {
        "source_item_ids" => [ 1 ],
        "milestone_id" => milestones(:setup).id,
        "milestone_item_id" => existing_item.id
      } ]
    }, 0)

    proposal = Ai::GenerateMilestoneProposal.new(project: project, user: users(:one), notes: [ note ], client: client).call

    assert_empty proposal[:existing_milestone_suggestions]
    assert_empty proposal[:new_milestones]
    assert_equal existing_item.name, proposal[:already_represented].first[:source_items].first
    assert_equal milestones(:setup).name, proposal[:already_represented].first[:milestone_name]
    assert_equal existing_item.name, proposal[:already_represented].first[:milestone_item_name]
  end

  test "minor confirming context can produce a successful no-change maintenance result" do
    project = projects(:public_website)
    note = project.project_notes.create!(user: users(:one), body: "The existing blue dashboard matches what I expected.")
    payload = {
      "unified_work_items" => [
        { "id" => 1, "name" => "Existing dashboard appearance confirmed", "state" => "context", "priority" => "normal", "source_evidence_ids" => [ 1 ] }
      ],
      "existing_milestone_suggestions" => [], "new_milestones" => [], "already_represented" => [],
      "deferred_work_items" => [], "unclassified_work_items" => []
    }

    proposal = Ai::GenerateMilestoneProposal.new(
      project: project, user: users(:one), notes: [ note ], client: FakeClient.new(payload, 0)
    ).call

    assert proposal[:no_changes]
    assert_empty proposal[:existing_milestone_suggestions]
    assert_empty proposal[:new_milestones]
    assert_empty proposal[:deferred_work_items]
    assert_empty proposal[:unclassified_work_items]
  end

  test "material new scope adds only the necessary delta and preserves completed work" do
    project = users(:one).projects.create!(name: "Mature roadmap", project_kind: :personal_project)
    access = project.milestones.create!(name: "Customers access the product", position: 1, status: :completed, completed_at: 1.day.ago)
    completed = access.milestone_items.create!(name: "Email and password access", position: 1, completed: true)
    core = project.milestones.create!(name: "Customers complete the core workflow", position: 2, status: :current)
    core.milestone_items.create!(name: "Finish the primary customer workflow", position: 1, completed: false)
    note = project.project_notes.create!(user: users(:one), body: "Add SSO login for enterprise customers.")
    payload = {
      "unified_work_items" => [
        { "id" => 1, "name" => "Enterprise customers can use SSO", "state" => "planned", "priority" => "high", "source_evidence_ids" => [ 1 ] }
      ],
      "existing_milestone_suggestions" => [],
      "new_milestones" => [
        { "name" => "Enterprise customers gain required access", "items" => [ { "name" => "Enterprise customers can use SSO", "unified_work_item_ids" => [ 1 ] } ] }
      ],
      "already_represented" => [], "deferred_work_items" => [], "unclassified_work_items" => []
    }

    proposal = Ai::GenerateMilestoneProposal.new(
      project: project, user: users(:one), notes: [ note ], client: FakeClient.new(payload, 0)
    ).call

    assert_not proposal[:no_changes]
    assert_empty proposal[:existing_milestone_suggestions]
    assert_equal [ "Enterprise customers can use SSO" ], proposal[:new_milestones].sole[:items].pluck(:name)

    Ai::ApplyMilestoneProposal.new(project: project, proposal: proposal).call
    assert_equal 3, project.milestones.count
    assert_equal 1, access.reload.milestone_items.count
    assert_predicate access, :completed?
    assert_predicate completed.reload, :completed?
    assert_equal "Email and password access", completed.name
    assert_predicate core.reload, :current?
  end

  test "one source section may support several necessary independently completable outcomes" do
    project = users(:one).projects.create!(name: "Syllabus planner decomposition", project_kind: :personal_project)
    note = project.project_notes.create!(user: users(:one), body: "Professors upload a syllabus and get a plan for every class meeting.")
    works = [
      "Interpret the syllabus topics, readings, assignments, and exams",
      "Determine the semester dates and actual class meeting cadence",
      "Generate a useful plan for every class meeting",
      "Let professors review and adjust individual meeting plans",
      "Save and revisit the semester plan"
    ]
    payload = {
      "unified_work_items" => works.each_with_index.map do |name, index|
        { "id" => index + 1, "name" => name, "state" => "planned", "priority" => "high", "source_evidence_ids" => [ 1 ] }
      end,
      "existing_milestone_suggestions" => [],
      "new_milestones" => [
        { "name" => "Syllabus becomes a semester structure", "items" => works.first(2).each_with_index.map { |name, index| { "name" => name, "unified_work_item_ids" => [ index + 1 ] } } },
        { "name" => "Professors control a useful meeting-by-meeting plan", "items" => works.drop(2).each_with_index.map { |name, index| { "name" => name, "unified_work_item_ids" => [ index + 3 ] } } }
      ],
      "already_represented" => [], "deferred_work_items" => [], "unclassified_work_items" => []
    }

    proposal = Ai::GenerateMilestoneProposal.new(
      project: project, user: users(:one), notes: [ note ], client: FakeClient.new(payload, 0)
    ).call

    items = proposal[:new_milestones].flat_map { |milestone| milestone[:items] }
    assert_equal 5, items.size
    assert items.all? { |item| item[:source_references].sole[:note_id] == note.id }
    assert_includes items.pluck(:name), "Determine the semester dates and actual class meeting cadence"
    assert_includes items.pluck(:name), "Let professors review and adjust individual meeting plans"
    assert_includes items.pluck(:name), "Save and revisit the semester plan"
  end

  test "additional milestone uses only current project structure and records its own feature" do
    project = projects(:public_website)
    project.project_notes.create!(user: users(:one), body: "This private note must not be sent")
    client = CapturingClient.new({
      "milestone" => {
        "name" => "Customer feedback validated",
        "items" => [ { "name" => "Run feedback sessions" }, { "name" => "Prioritize findings" } ]
      }
    })

    proposal = Ai::GenerateAdditionalMilestone.new(project: project, user: users(:one), client: client).call

    assert_equal "Customer feedback validated", proposal[:new_milestones].first[:name]
    assert_empty proposal[:existing_milestone_suggestions]
    assert_includes client.input, project.name
    assert_includes client.input, milestones(:setup).name
    assert_not_includes client.input, "This private note must not be sent"
    assert_match(/exactly one new outcome-oriented milestone/, client.instructions)
    assert_match(/Do not assume access to an original requirements document or regenerate the project plan/, client.instructions)
    assert_equal Ai::GenerateAdditionalMilestone::MAX_OUTPUT_TOKENS, client.max_output_tokens
    assert project.ai_generations.last.additional_milestone?
  end

  test "additional milestone needs existing project context before contacting OpenAI" do
    project = users(:one).projects.create!(name: "Empty project", project_kind: :personal_project)
    client = FakeClient.new({}, 0)

    assert_raises(Ai::Error) do
      Ai::GenerateAdditionalMilestone.new(project: project, user: users(:one), client: client).call
    end

    assert_equal 0, client.calls
  end

  test "daily allowance is enforced before contacting the provider and remains project based" do
    limited_project = projects(:public_website)
    other_project = projects(:private_app)
    10.times do
      limited_project.ai_generations.create!(user: users(:one), feature: :project_plan, status: :succeeded, generated_at: Time.current)
    end
    payload = { "project_title" => nil, "milestones" => [ { "name" => "Launch", "items" => [] } ] }
    client = FakeClient.new(payload, 0)

    assert_raises(Ai::QuotaExceededError) do
      Ai::GenerateProjectPlan.new(project: limited_project, user: users(:one), requirements: "Launch", client: client).call
    end
    assert_equal 0, client.calls

    Ai::GenerateProjectPlan.new(project: other_project, user: users(:one), requirements: "Launch", client: client).call
    assert_equal 1, client.calls
  end

  test "milestone proposal ignores an AI milestone id outside the project" do
    project = projects(:public_website)
    note = project.project_notes.create!(user: users(:one), body: "Prepare the launch email")
    foreign_milestone = projects(:private_app).milestones.create!(name: "Foreign", position: 99)
    client = FakeClient.new({
      "existing_milestone_suggestions" => [
        { "milestone_id" => foreign_milestone.id, "items" => [ { "name" => "Must not cross projects" } ] },
        { "milestone_id" => milestones(:setup).id, "items" => [ { "name" => "Write launch email" } ] }
      ],
      "new_milestones" => []
    }, 0)

    proposal = Ai::GenerateMilestoneProposal.new(project: project, user: users(:one), notes: [ note ], client: client).call

    assert_equal [ milestones(:setup).id ], proposal[:existing_milestone_suggestions].pluck(:milestone_id)
  end

  test "milestone proposal keeps selected notes distinct and excludes unselected notes" do
    project = projects(:public_website)
    older = project.project_notes.create!(user: users(:one), body: "Include the customer interview follow-up")
    unselected = project.project_notes.create!(user: users(:one), body: "Do not include this archived brainstorm")
    newer = project.project_notes.create!(user: users(:one), body: "Include the launch checklist")
    client = CapturingClient.new({
      "actionable_note_items" => [
        { "id" => 1, "note_index" => 1, "text" => "Include the launch checklist" },
        { "id" => 2, "note_index" => 2, "text" => "Include the customer interview follow-up" }
      ],
      "existing_milestone_suggestions" => [
        { "milestone_id" => milestones(:setup).id, "items" => [
          { "name" => "Prepare launch checklist", "source_item_ids" => [ 1 ] },
          { "name" => "Follow up on the customer interview", "source_item_ids" => [ 2 ] }
        ] }
      ],
      "new_milestones" => [],
      "already_represented" => []
    })

    Ai::GenerateMilestoneProposal.new(project: project, user: users(:one), notes: [ newer, older ], client: client).call

    assert_includes client.input, "EVIDENCE 1"
    assert_includes client.input, "EVIDENCE 2"
    assert_includes client.input, newer.body
    assert_includes client.input, older.body
    assert_not_includes client.input, unselected.body
    assert_operator client.input.index(newer.body), :<, client.input.index(older.body)
  end

  test "milestone proposal rejects oversized selected notes before quota or provider use" do
    project = projects(:public_website)
    notes = 7.times.map do |index|
      project.project_notes.create!(user: users(:one), body: "#{index}#{'x' * 9_999}")
    end
    client = FakeClient.new({}, 0)

    error = assert_raises(Ai::Error) do
      Ai::GenerateMilestoneProposal.new(project: project, user: users(:one), notes: notes, client: client).call
    end

    assert_match(/selected notes are too long/i, error.message)
    assert_equal 0, client.calls
    assert_empty project.ai_generations
  end

  test "appending an AI plan preserves the existing current milestone" do
    project = projects(:public_website)

    Ai::ApplyProjectPlan.new(
      project: project,
      plan: {
        project_title: project.name,
        milestones: [ { name: "Release readiness", items: [] } ]
      }
    ).call

    assert_predicate milestones(:authentication).reload, :current?
    assert_predicate project.milestones.last, :upcoming?
    assert_equal 1, project.milestones.current.count
  end

  test "CSV completion and provenance survive generation and repeated application without renaming or duplication" do
    project = users(:one).projects.create!(name: "Launch my SaaS", project_kind: :personal_project)
    project.resources.attach(
      io: StringIO.new("Summary,Status,Description\nBuild email and password authentication,Done,Secure sign in\nAdd password reset flow,Completed,Reset access\nAdd workspace invitations,In Review,Invite teammates"),
      filename: "signalnest.csv",
      content_type: "text/csv"
    )
    document = project.resources.attachments.last
    first_client = FakeClient.new({
      "project_title" => "AI renamed project",
      "milestones" => [ {
        "name" => "Account access",
        "items" => [
          { "name" => "Email/password authentication", "source_item_ids" => [ 1 ] },
          { "name" => "Password reset", "source_item_ids" => [ 2 ] },
          { "name" => "Workspace invitations", "source_item_ids" => [ 3 ] }
        ]
      } ]
    }, 0)

    first_plan = Ai::GenerateProjectPlan.new(project: project, user: users(:one), requirements: "", documents: [ document ], client: first_client).call
    assert_equal [ true, true, false ], first_plan[:milestones].first[:items].pluck(:completed)
    assert_equal [ 2, 3, 4 ], first_plan[:milestones].first[:items].map { |item| item[:source_references].sole[:row_number] }

    Ai::ApplyProjectPlan.new(project: project, plan: first_plan).call
    milestone_count = project.milestones.count
    item_count = project.milestones.joins(:milestone_items).count
    progress = project.progress_percentage
    original_slug = project.slug

    second_plan = first_plan.deep_dup
    second_plan[:project_title] = "Another implicit rename"
    second_plan[:milestones].first[:name] = "Authentication and team access"
    second_plan[:milestones].first[:items].first[:name] = "Secure authentication with email and password"
    Ai::ApplyProjectPlan.new(project: project, plan: second_plan).call
    Ai::ApplyProjectPlan.new(project: project, plan: second_plan).call

    assert_equal milestone_count, project.milestones.count
    assert_equal item_count, project.milestones.joins(:milestone_items).count
    assert_equal progress, project.progress_percentage
    assert_equal "Launch my SaaS", project.name
    assert_equal original_slug, project.slug
    assert_equal [ true, true, false ], project.milestones.first.milestone_items.pluck(:completed)
    assert_equal "signalnest.csv", project.milestones.first.milestone_items.first.source_references.sole.fetch("filename")
  end

  test "distinct stable CSV identities never semantic merge and review counts equal applied counts" do
    project = users(:one).projects.create!(name: "SignalNest integrity", project_kind: :personal_project)
    risky_pairs = [
      [ "Email/password authentication", "Password reset" ],
      [ "Workspace invitations", "Rename workspace" ],
      [ "Manual feedback capture", "Last feedback date on customer profile" ],
      [ "Unread mention badge", "Mark all notifications read" ],
      [ "Customer email notifications", "Internal team email notifications" ],
      [ "Customer feedback tags", "Customer profile tags" ]
    ]
    names = risky_pairs.flatten + Array.new(20) { |index| "Distinct deliverable #{index + 1}" }
    milestones = 7.times.map do |milestone_index|
      items = names.each_slice(5).to_a.fetch(milestone_index, []).map.with_index do |name, item_index|
        row = milestone_index * 5 + item_index + 2
        {
          name: name,
          source_references: [ {
            document_id: 900, filename: "signalnest_jira_import.csv", row_number: row,
            source_item: name, imported_status: "To Do", completed: false
          } ]
        }
      end
      { name: "SignalNest milestone #{milestone_index + 1}", items: items }
    end
    proposal = Ai::ReconcileMilestoneProposal.new(
      project: project,
      proposal: { existing_milestone_suggestions: [], new_milestones: milestones }
    ).call

    assert_equal 7, proposal[:new_milestones].count
    assert_equal 32, proposal[:new_milestones].sum { |milestone| milestone[:items].count }
    assert proposal[:new_milestones].all? { |milestone| milestone[:change_kind] == "New" }
    assert proposal[:new_milestones].flat_map { |milestone| milestone[:items] }.all? { |item| item[:operation] == "New" }

    Ai::ApplyMilestoneProposal.new(project: project, proposal: proposal).call

    assert_equal 7, project.milestones.count
    assert_equal 32, project.milestones.joins(:milestone_items).count
    assert_equal names.sort, project.milestones.includes(:milestone_items).flat_map(&:milestone_items).map(&:name).sort
    assert_equal 1, project.milestones.current.count
  end

  test "semantic reconciliation chooses the best existing deliverable instead of the first acceptable one" do
    project = users(:one).projects.create!(name: "Best reconciliation target", project_kind: :personal_project)
    milestone = project.milestones.create!(name: "Feedback management", position: 1, status: :current)
    search = milestone.milestone_items.create!(name: "Search and filter feedback by status and tag", position: 1)
    tags = milestone.milestone_items.create!(name: "Create and apply multiple tags to feedback entries", position: 2)
    reference = {
      document_id: 5, filename: "existing-work.csv", row_number: 2, source_issue_key: "WORK-2",
      source_item: "Add tags to feedback", description: "Apply multiple tags to feedback entries.",
      imported_status: "Done", completed: true
    }

    proposal = Ai::ReconcileMilestoneProposal.new(
      project: project,
      proposal: {
        existing_milestone_suggestions: [ { milestone_id: milestone.id, items: [ { name: "Add tags to feedback", source_references: [ reference ] } ] } ],
        new_milestones: []
      }
    ).call

    item = proposal[:existing_milestone_suggestions].sole[:items].sole
    assert_equal tags.id, item[:target_item_id]
    assert_not_equal search.id, item[:target_item_id]
  end

  test "semantic reconciliation requires distinctive work terms and avoids generic false merges" do
    project = users(:one).projects.create!(name: "Distinct semantic work", project_kind: :personal_project)
    milestone = project.milestones.create!(name: "Product work", position: 1, status: :current)
    comments = milestone.milestone_items.create!(name: "Add internal comments to feedback", position: 1)
    mentions = milestone.milestone_items.create!(name: "Support mentions in comments and notifications", position: 2)
    editing = milestone.milestone_items.create!(name: "Edit or delete feedback", position: 3)
    profile = milestone.milestone_items.create!(name: "Show last feedback date in customer profile", position: 4)
    proposal = Ai::ReconcileMilestoneProposal.new(
      project: project,
      proposal: {
        existing_milestone_suggestions: [ { milestone_id: milestone.id, items: [
          { name: "Support @mentions in comments", source_references: [ { filename: "work.csv", row_number: 2, source_issue_key: "WORK-2" } ] },
          { name: "Sort themes by activity", source_references: [ { filename: "work.csv", row_number: 3, source_issue_key: "WORK-3" } ] },
          { name: "Add feedback deletion confirmation", source_references: [ { filename: "work.csv", row_number: 4, source_issue_key: "WORK-4" } ] },
          { name: "Copy customer email from profile", source_references: [ { filename: "work.csv", row_number: 5, source_issue_key: "WORK-5" } ] }
        ] } ],
        new_milestones: []
      }
    ).call

    mention, sorting, confirmation, copy_email = proposal[:existing_milestone_suggestions].sole[:items]
    assert_equal mentions.id, mention[:target_item_id]
    assert_not_equal comments.id, mention[:target_item_id]
    assert_equal "New", sorting[:operation]
    assert_equal "New", confirmation[:operation]
    assert_not_equal editing.id, sorting[:target_item_id]
    assert_not_equal editing.id, confirmation[:target_item_id]
    assert_equal "New", copy_email[:operation]
    assert_not_equal profile.id, copy_email[:target_item_id]
  end

  test "semantic reconciliation reuses shared source evidence when a structured title is phrased differently" do
    project = users(:one).projects.create!(name: "Evidence-backed reconciliation", project_kind: :personal_project)
    milestone = project.milestones.create!(name: "Feedback", position: 1, status: :current)
    existing = milestone.milestone_items.create!(
      name: "Allow pasting of longer feedback notes without losing formatting", position: 1,
      source_references: [ { source_item: "Support pasting longer feedback notes without formatting loss" } ]
    )
    proposal = Ai::ReconcileMilestoneProposal.new(
      project: project,
      proposal: {
        existing_milestone_suggestions: [ { milestone_id: milestone.id, items: [ {
          name: "Support rich text formatting in feedback",
          source_references: [
            { source_item: "Support pasting longer feedback notes without formatting loss" },
            { filename: "work.csv", row_number: 2, source_issue_key: "WORK-2", source_item: "Support rich text formatting in feedback" }
          ]
        } ] } ],
        new_milestones: []
      }
    ).call

    assert_equal existing.id, proposal[:existing_milestone_suggestions].sole[:items].sole[:target_item_id]
  end

  test "implementation work cannot semantic merge into validation coverage" do
    project = users(:one).projects.create!(name: "Validation boundary", project_kind: :personal_project)
    milestone = project.milestones.create!(name: "Launch", position: 1, status: :current)
    milestone.milestone_items.create!(
      name: "Verify critical account workflows with automated launch coverage", position: 1,
      source_references: [ { source_item: "Test password reset before launch" } ]
    )
    proposal = Ai::ReconcileMilestoneProposal.new(
      project: project,
      proposal: {
        existing_milestone_suggestions: [ { milestone_id: milestone.id, items: [ {
          name: "Add password reset flow",
          source_references: [ { filename: "work.csv", row_number: 2, source_issue_key: "WORK-2", source_item: "Add password reset flow" } ]
        } ] } ],
        new_milestones: []
      }
    ).call

    assert_equal "New", proposal[:existing_milestone_suggestions].sole[:items].sole[:operation]
  end

  test "outcome consolidation cannot transfer structured completion to related unstructured work" do
    service = Ai::GenerateMilestoneProposal.new(
      project: projects(:public_website), user: users(:one), notes: [], client: CapturingClient.new({})
    )
    groups = [ { name: "Insights", items: [
      { name: "Dashboard with trending tags", completed: true, source_references: [ { source_kind: "requirements_document", source_item: "Dashboard insights" } ] },
      { name: "Add tags to feedback", completed: true, source_references: [ {
        source_kind: "structured_work", filename: "work.csv", row_number: 2, source_issue_key: "WORK-2",
        source_item: "Add tags to feedback", imported_status: "Done"
      } ] }
    ] } ]

    service.send(:consolidate_normalized_outcomes!, groups)

    assert_equal [ "Dashboard with trending tags", "Add tags to feedback" ], groups.sole[:items].pluck(:name)
  end

  test "reconciled new structured work follows compatible existing project structure" do
    project = users(:one).projects.create!(name: "Structured placement", project_kind: :personal_project)
    collaboration = project.milestones.create!(name: "Enable team collaboration and notifications", position: 1, status: :current)
    customer = project.milestones.create!(name: "Build useful customer context and profiles", position: 2, status: :upcoming)
    service = Ai::GenerateMilestoneProposal.new(
      project: project, user: users(:one), notes: [], client: CapturingClient.new({})
    )
    proposal = {
      existing_milestone_suggestions: [ {
        milestone_id: collaboration.id, milestone_name: collaboration.name, change_kind: "Updated",
        items: [ { name: "Copy customer email from profile", operation: "New", source_references: [] } ]
      } ],
      new_milestones: []
    }

    service.send(:realign_reconciled_project_structure!, proposal)

    assert_equal customer.id, proposal[:existing_milestone_suggestions].sole[:milestone_id]
    assert_equal [ "Copy customer email from profile" ], proposal[:existing_milestone_suggestions].sole[:items].pluck(:name)
  end

  test "reconciled existing structured work can correct a conflicting milestone target" do
    project = users(:one).projects.create!(name: "Correct structured placement", project_kind: :personal_project)
    collaboration = project.milestones.create!(name: "Enable team collaboration and notifications", position: 1, status: :current)
    customer = project.milestones.create!(name: "Build useful customer context and profiles", position: 2, status: :upcoming)
    item = collaboration.milestone_items.create!(
      name: "Copy customer email from profile", position: 1,
      source_references: [ { source_kind: "structured_work", filename: "work.csv", row_number: 2, imported_status: "To Do" } ]
    )
    service = Ai::GenerateMilestoneProposal.new(
      project: project, user: users(:one), notes: [], client: CapturingClient.new({})
    )
    proposal = {
      existing_milestone_suggestions: [ {
        milestone_id: customer.id, milestone_name: customer.name, change_kind: "Updated",
        items: [ { name: item.name, operation: "Updated", target_item_id: item.id, target_milestone_id: collaboration.id } ]
      } ],
      new_milestones: []
    }

    service.send(:realign_reconciled_project_structure!, proposal)

    reconciled = proposal[:existing_milestone_suggestions].sole[:items].sole
    assert_equal customer.id, proposal[:existing_milestone_suggestions].sole[:milestone_id]
    assert_equal customer.id, reconciled[:target_milestone_id]
  end

  test "reconciled work with prior roadmap evidence preserves its established milestone" do
    project = users(:one).projects.create!(name: "Preserve established structure", project_kind: :personal_project)
    feedback = project.milestones.create!(name: "Capture and manage customer feedback", position: 1, status: :current)
    usability = project.milestones.create!(name: "Optimize usability on multiple devices", position: 2, status: :upcoming)
    item = usability.milestone_items.create!(
      name: "Reset feedback filters reliably", position: 1,
      source_references: [
        { source_kind: "project_note", source_item: "Clear feedback filters" },
        { source_kind: "structured_work", filename: "work.csv", row_number: 2, imported_status: "In Review" }
      ]
    )
    service = Ai::GenerateMilestoneProposal.new(
      project: project, user: users(:one), notes: [], client: CapturingClient.new({})
    )
    proposal = {
      existing_milestone_suggestions: [ {
        milestone_id: feedback.id, milestone_name: feedback.name, change_kind: "Updated",
        items: [ { name: item.name, operation: "Updated", target_item_id: item.id, target_milestone_id: usability.id } ]
      } ],
      new_milestones: []
    }

    service.send(:realign_reconciled_project_structure!, proposal)

    assert_equal usability.id, proposal[:existing_milestone_suggestions].sole[:milestone_id]
    assert_equal usability.id, proposal[:existing_milestone_suggestions].sole[:items].sole[:target_milestone_id]
  end

  test "existing user account milestones classify as access outcomes" do
    service = Ai::GenerateMilestoneProposal.new(
      project: projects(:public_website), user: users(:one), notes: [], client: CapturingClient.new({})
    )

    assert_equal :access, service.send(:roadmap_group_concept, "Implement secure user accounts and onboarding workflows")
  end

  test "apply can relocate a reconciled sourced item to the reviewed existing milestone" do
    project = users(:one).projects.create!(name: "Structured relocation", project_kind: :personal_project)
    collaboration = project.milestones.create!(name: "Enable team collaboration and notifications", position: 1, status: :current)
    customer = project.milestones.create!(name: "Build useful customer context and profiles", position: 2, status: :upcoming)
    reference = { filename: "work.csv", row_number: 2, source_issue_key: "WORK-2", source_item: "Copy customer email from profile", imported_status: "To Do", completed: false }
    item = collaboration.milestone_items.create!(name: "Copy customer email from profile", position: 1, source_references: [ reference ])
    proposal = {
      existing_milestone_suggestions: [ {
        milestone_id: customer.id,
        items: [ { name: item.name, operation: "Updated", target_item_id: item.id, target_milestone_id: customer.id, source_references: [ reference ] } ]
      } ],
      new_milestones: []
    }

    Ai::ApplyMilestoneProposal.new(project: project, proposal: proposal).call

    assert_equal customer.id, item.reload.milestone_id
  end

  test "a later unsourced semantic merge cannot reopen or rename sourced completed work" do
    project = users(:one).projects.create!(name: "Preserve sourced truth", project_kind: :personal_project)
    milestone = project.milestones.create!(name: "Feedback", position: 1, status: :current)
    structured = { filename: "work.csv", row_number: 2, source_issue_key: "WORK-2", source_item: "Add tags to feedback", imported_status: "Done", completed: true }
    item = milestone.milestone_items.create!(name: "Add tags to feedback", position: 1, completed: true, source_references: [ structured ])
    proposal = {
      existing_milestone_suggestions: [ {
        milestone_id: milestone.id,
        items: [
          { name: "Add tags to feedback", operation: "Updated", target_item_id: item.id, target_milestone_id: milestone.id, source_references: [ structured ] },
          { name: "Duplicate feedback entries", operation: "Merged", target_item_id: item.id, target_milestone_id: milestone.id,
            source_references: [ { source_kind: "project_note", source_item: "Duplicate feedback entries", completed: false } ] }
        ]
      } ],
      new_milestones: []
    }

    Ai::ApplyMilestoneProposal.new(project: project, proposal: proposal).call

    assert_equal "Add tags to feedback", item.reload.name
    assert item.completed?
    assert_equal "Done", item.source_references.find { |reference| reference["source_issue_key"] == "WORK-2" }["imported_status"]
  end

  test "one model item cannot collapse distinct unfinished structured titles through similar descriptions" do
    project = users(:one).projects.create!(name: "Distinct unfinished work", project_kind: :personal_project)
    project.resources.attach(
      io: StringIO.new("Summary,Description,Status\nCreate customer profiles,Manage customer profile data,To Do\nMerge duplicate customer profiles,Manage customer profile data,To Do\nSort themes by activity,Manage customer profile data,To Do"),
      filename: "work.csv", content_type: "text/csv"
    )
    document = project.resources.attachments.last
    client = CapturingClient.new({
      "unified_work_items" => [
        { "id" => 1, "name" => "Manage customer profiles and themes", "state" => "planned", "priority" => "medium", "source_evidence_ids" => [ 1, 2, 3 ] }
      ],
      "existing_milestone_suggestions" => [],
      "new_milestones" => [ {
        "name" => "Customer context",
        "items" => [ { "name" => "Manage customer profiles and themes", "unified_work_item_ids" => [ 1 ] } ]
      } ],
      "already_represented" => [], "deferred_work_items" => [], "unclassified_work_items" => []
    })

    proposal = Ai::GenerateMilestoneProposal.new(
      project: project, user: users(:one), notes: [], documents: [ document ], client: client
    ).call

    assert_equal [ "Create customer profiles", "Merge duplicate customer profiles", "Sort themes by activity" ].sort,
      proposal[:new_milestones].flat_map { |milestone| milestone[:items] }.pluck(:name).sort
  end

  test "compatible structured rows targeting one deliverable consolidate before apply" do
    project = users(:one).projects.create!(name: "Consolidated evidence", project_kind: :personal_project)
    milestone = project.milestones.create!(name: "Feedback management", position: 1, status: :current)
    existing = milestone.milestone_items.create!(name: "Search and filter feedback", position: 1)
    references = [
      { document_id: 8, filename: "existing-work.csv", row_number: 2, source_issue_key: "WORK-2", source_item: "Search feedback", imported_status: "In Progress", completed: false },
      { document_id: 8, filename: "existing-work.csv", row_number: 3, source_issue_key: "WORK-3", source_item: "Filter feedback", imported_status: "To Do", completed: false }
    ]
    proposal = Ai::ReconcileMilestoneProposal.new(
      project: project,
      proposal: {
        existing_milestone_suggestions: [ { milestone_id: milestone.id, items: [
          { name: "Search feedback", source_references: [ references.first ] },
          { name: "Filter feedback", source_references: [ references.second ] }
        ] } ],
        new_milestones: []
      }
    ).call

    reviewed = proposal[:existing_milestone_suggestions].sole[:items].sole
    assert_equal existing.id, reviewed[:target_item_id]
    assert_equal %w[WORK-2 WORK-3], reviewed[:source_references].pluck(:source_issue_key)

    Ai::ApplyMilestoneProposal.new(project: project, proposal: proposal).call

    assert_equal %w[WORK-2 WORK-3], existing.reload.source_references.pluck("source_issue_key")
    assert_not_predicate existing, :completed?
  end

  test "new evidence for an identically named milestone updates it and preserves structured metadata" do
    project = users(:one).projects.create!(name: "Stable milestone structure", project_kind: :personal_project)
    milestone = project.milestones.create!(name: "Pass launch readiness gates", position: 1, status: :current)
    milestone.milestone_items.create!(name: "Monitor production errors", position: 1)
    reference = {
      document_id: 9, filename: "existing-work.csv", row_number: 4, source_issue_key: "WORK-4",
      source_item: "Add legal links", description: "Expose required policy links.", item_type: "Task",
      imported_status: "To Do", priority: "High", labels: %w[launch legal], parent_key: "WORK-1",
      parent_item: "Launch readiness", container: false, completed: false
    }
    proposal = Ai::ReconcileMilestoneProposal.new(
      project: project,
      proposal: {
        existing_milestone_suggestions: [],
        new_milestones: [ { name: "Pass launch readiness gates", items: [ { name: "Add legal links", source_references: [ reference ] } ] } ]
      }
    ).call

    reviewed = proposal[:new_milestones].sole
    assert_equal "Updated", reviewed[:operation]
    assert_equal milestone.id, reviewed[:target_milestone_id]

    Ai::ApplyMilestoneProposal.new(project: project, proposal: proposal).call

    assert_equal 1, project.milestones.count
    stored = milestone.milestone_items.find_by!(name: "Add legal links").source_references.sole
    assert_equal "High", stored.fetch("priority")
    assert_equal %w[launch legal], stored.fetch("labels")
    assert_equal "Launch readiness", stored.fetch("parent_item")
    assert_equal false, stored.fetch("container")
  end

  test "completion and provenance cannot leak across distinct sourced work" do
    project = users(:one).projects.create!(name: "No completion leak", project_kind: :personal_project)
    proposal = {
      existing_milestone_suggestions: [],
      new_milestones: [ {
        name: "Customer feedback capture",
        items: [
          {
            name: "Create manual feedback entry form",
            source_references: [ { document_id: 1, filename: "signalnest.csv", row_number: 2, source_item: "Manual feedback form", imported_status: "Done", completed: true } ]
          },
          {
            name: "Show last feedback date on customer profile",
            source_references: [ { document_id: 1, filename: "signalnest.csv", row_number: 3, source_item: "Last feedback date", imported_status: "To Do", completed: false } ]
          }
        ]
      } ]
    }

    Ai::ApplyMilestoneProposal.new(project: project, proposal: proposal).call

    assert_equal 2, project.milestones.sole.milestone_items.count
    done, todo = project.milestones.sole.milestone_items.to_a
    assert_predicate done, :completed?
    assert_not_predicate todo, :completed?
    assert_equal [ 2 ], done.source_references.pluck("row_number")
    assert_equal [ 3 ], todo.source_references.pluck("row_number")
  end

  test "a valid but unrelated model source id cannot transfer provenance or completion" do
    project = users(:one).projects.create!(name: "Validate model provenance", project_kind: :personal_project)
    project.resources.attach(
      io: StringIO.new("Summary,Status\nBuild email and password authentication,Done"),
      filename: "signalnest.csv",
      content_type: "text/csv"
    )
    client = FakeClient.new({
      "project_title" => nil,
      "milestones" => [ {
        "name" => "Launch readiness",
        "items" => [ { "name" => "Set up production monitoring", "source_item_ids" => [ 1 ] } ]
      } ]
    }, 0)

    plan = Ai::GenerateProjectPlan.new(
      project: project, user: users(:one), requirements: "", documents: [ project.resources.attachments.last ], client: client
    ).call
    item = plan[:milestones].sole[:items].sole

    assert_empty item[:source_references]
    assert_not item[:completed]
  end

  test "source validation chooses the unique best CSV row instead of a wrong valid model id" do
    project = users(:one).projects.create!(name: "Best source match", project_kind: :personal_project)
    project.resources.attach(
      io: StringIO.new("Summary,Status\nCustomer feedback tags,Done\nCustomer profile tags,To Do\nCancellation does not update UI immediately,To Do"),
      filename: "work.csv",
      content_type: "text/csv"
    )
    client = FakeClient.new({
      "project_title" => nil,
      "milestones" => [ {
        "name" => "Product work",
        "items" => [
          { "name" => "Customer feedback tags", "source_item_ids" => [ 2 ] },
          { "name" => "Fix UI update delay after subscription cancellation", "source_item_ids" => [ 3 ] }
        ]
      } ]
    }, 0)

    plan = Ai::GenerateProjectPlan.new(
      project: project, user: users(:one), requirements: "", documents: [ project.resources.attachments.last ], client: client
    ).call
    rows = plan[:milestones].sole[:items].map { |item| item[:source_references].sole[:row_number] }

    assert_equal [ 2, 4 ], rows
    assert_equal [ true, false ], plan[:milestones].sole[:items].pluck(:completed)
  end

  test "model grouping cannot combine distinct stable CSV identities" do
    project = users(:one).projects.create!(name: "Split model grouping", project_kind: :personal_project)
    project.resources.attach(
      io: StringIO.new("Summary,Status\nCustomer email notifications,Done\nInternal team email notifications,To Do"),
      filename: "work.csv",
      content_type: "text/csv"
    )
    document = project.resources.attachments.last
    client = FakeClient.new({
      "actionable_note_items" => [
        { "id" => 1, "note_index" => 1, "text" => "Customer email notifications" },
        { "id" => 2, "note_index" => 1, "text" => "Internal team email notifications" }
      ],
      "existing_milestone_suggestions" => [],
      "new_milestones" => [ {
        "name" => "Notifications",
        "items" => [ { "name" => "Email notifications", "source_item_ids" => [ 1, 2 ] } ]
      } ],
      "already_represented" => []
    }, 0)

    proposal = Ai::GenerateMilestoneProposal.new(
      project: project, user: users(:one), notes: [], documents: [ document ], client: client
    ).call
    items = proposal[:new_milestones].sole[:items]

    assert_equal 2, items.count
    assert_equal [ 2, 3 ], items.map { |item| item[:source_references].sole[:row_number] }
    assert_equal [ true, false ], items.pluck(:completed)
  end

  test "an applied unchanged PDF is reviewed as preserved and cannot create empty groups" do
    project = users(:one).projects.create!(name: "Accepted PDF", project_kind: :personal_project)
    project.resources.attach(io: StringIO.new("cached"), filename: "requirements.pdf", content_type: "application/pdf")
    document = project.resources.attachments.last
    document.blob.update!(metadata: document.blob.metadata.merge(
      Ai::ExtractDocumentText::CACHE_VERSION_KEY => Ai::ExtractDocumentText::CACHE_VERSION,
      Ai::ExtractDocumentText::CACHE_TEXT_KEY => "Provide responsive layouts for desktop and mobile.",
      Ai::ExtractDocumentText::CACHE_SOURCE_ITEMS_KEY => []
    ))
    project.ai_generations.create!(
      user: users(:one), feature: :project_plan, status: :succeeded, generated_at: Time.current,
      source_document_ids: [ document.id ], applied_at: Time.current
    )
    client = FakeClient.new({
      "actionable_note_items" => [ { "id" => 1, "note_index" => 1, "text" => "Responsive layouts" } ],
      "existing_milestone_suggestions" => [],
      "new_milestones" => [ { "name" => "Polish", "items" => [ { "name" => "Support responsive layouts", "source_item_ids" => [ 1 ] } ] } ],
      "already_represented" => []
    }, 0)

    proposal = Ai::GenerateMilestoneProposal.new(
      project: project, user: users(:one), notes: [], documents: [ document ], client: client
    ).call

    assert_empty proposal[:new_milestones]
    assert_equal "requirements.pdf", proposal[:already_represented].sole[:source_items].sole
    assert_equal "Already applied; no new mutation proposed", proposal[:already_represented].sole[:milestone_item_name]
  end

  test "replacement import uses durable file row identity to update reworded work" do
    project = users(:one).projects.create!(name: "Replacement import", project_kind: :personal_project)
    original = {
      document_id: 31, filename: "replacement.csv", row_number: 2,
      source_item: "Invite workspace members", imported_status: "To Do", completed: false
    }
    replacement = original.merge(
      document_id: 32, source_item: "Invite teammates into the workspace", imported_status: "Done", completed: true
    )
    first = { existing_milestone_suggestions: [], new_milestones: [ { name: "Team access", items: [ { name: "Invite workspace members", source_references: [ original ] } ] } ] }
    Ai::ApplyMilestoneProposal.new(project: project, proposal: first).call
    second = Ai::ReconcileMilestoneProposal.new(
      project: project,
      proposal: { existing_milestone_suggestions: [], new_milestones: [ { name: "Team access", items: [ { name: "Invite teammates into the workspace", source_references: [ replacement ] } ] } ] }
    ).call

    assert_equal "Updated", second[:new_milestones].sole[:items].sole[:operation]
    Ai::ApplyMilestoneProposal.new(project: project, proposal: second).call

    assert_equal 1, project.milestones.count
    assert_equal 1, project.milestones.joins(:milestone_items).count
    item = project.milestones.sole.milestone_items.sole
    assert_equal "Invite teammates into the workspace", item.name
    assert_predicate item, :completed?
    assert_equal 32, item.source_references.sole.fetch("document_id")
  end

  test "regenerating a completed milestone keeps existing truth and still adds legitimate new work" do
    project = users(:one).projects.create!(name: "Stable regeneration", project_kind: :personal_project)
    reference = { document_id: 91, filename: "work.csv", row_number: 2, source_item: "Authentication", imported_status: "Done", completed: true }
    original = {
      project_title: "Ignored",
      milestones: [ { name: "Account access", items: [ { name: "Authentication", source_references: [ reference ] } ] } ]
    }
    Ai::ApplyProjectPlan.new(project: project, plan: original).call
    milestone = project.milestones.sole
    assert_predicate milestone, :completed?

    Ai::ApplyProjectPlan.new(project: project, plan: original).call
    assert_predicate milestone.reload, :completed?
    assert_equal 1, milestone.milestone_items.count

    expanded = original.deep_dup
    expanded[:milestones].first[:items] << { name: "Add recovery codes" }
    Ai::ApplyProjectPlan.new(project: project, plan: expanded).call

    assert_equal 1, project.milestones.count
    assert_equal 2, milestone.reload.milestone_items.count
    assert_predicate milestone.milestone_items.find_by!(name: "Authentication"), :completed?
    assert_predicate milestone, :current?
  end

  test "an AI milestone proposal starts its first milestone when nothing is current" do
    project = users(:one).projects.create!(name: "Unstarted plan", project_kind: :personal_project)

    Ai::ApplyMilestoneProposal.new(
      project: project,
      proposal: {
        existing_milestone_suggestions: [],
        new_milestones: [
          { name: "First phase", items: [] },
          { name: "Second phase", items: [] }
        ]
      }
    ).call

    assert_predicate project.milestones.first, :current?
    assert_predicate project.milestones.second, :upcoming?
  end

  test "invalid structured data records a failed generation" do
    project = users(:one).projects.create!(name: "Empty new plan", project_kind: :personal_project)
    client = FakeClient.new({ "project_title" => nil, "milestones" => [] }, 0)

    assert_raises(Ai::InvalidResponseError) do
      Ai::GenerateProjectPlan.new(project: project, user: users(:one), requirements: "Too vague", client: client).call
    end

    assert project.ai_generations.last.failed?
  end

  test "existing project plan generation accepts a no-change result" do
    project = projects(:public_website)
    client = FakeClient.new({ "project_title" => nil, "milestones" => [] }, 0)

    plan = Ai::GenerateProjectPlan.new(
      project: project, user: users(:one), requirements: "The current product still matches the brief", client: client
    ).call

    assert plan[:no_changes]
    assert_empty plan[:milestones]
    assert project.ai_generations.last.succeeded?
  end

  test "project plan still rejects names outside server-side limits" do
    project = projects(:public_website)
    client = FakeClient.new({
      "project_title" => nil,
      "milestones" => [ { "name" => "Valid milestone", "items" => [ { "name" => "x" * 161 } ] } ]
    }, 0)

    error = assert_raises(Ai::InvalidResponseError) do
      Ai::GenerateProjectPlan.new(project: project, user: users(:one), requirements: "Launch", client: client).call
    end

    assert_equal "Deliverabl returned an incomplete proposal. Please try again.", error.message
    assert project.ai_generations.last.failed?
  end
end
