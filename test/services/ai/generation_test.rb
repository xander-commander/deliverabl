require "test_helper"

class Ai::GenerationTest < ActiveSupport::TestCase
  FakeClient = Struct.new(:payload, :calls) do
    def generate(**)
      self.calls += 1
      Ai::Client::Result.new(data: payload, response_id: "resp_test")
    end
  end

  CapturingClient = Struct.new(:payload, :input, :instructions, :schema, :max_output_tokens) do
    def generate(input:, instructions:, schema:, max_output_tokens: nil, **)
      self.input = input
      self.instructions = instructions
      self.schema = schema
      self.max_output_tokens = max_output_tokens
      Ai::Client::Result.new(data: payload, response_id: "resp_file_test")
    end
  end

  test "all planning flows use the low-latency project planning model" do
    assert_equal ENV.fetch("OPENAI_PROJECT_PLAN_MODEL", "gpt-4.1-mini"), Rails.application.config.x.ai.project_plan_model
    assert_equal ENV.fetch("OPENAI_MODEL", "gpt-5-mini"), Rails.application.config.x.ai.model
    assert_equal Rails.application.config.x.ai.project_plan_model, Rails.application.config.x.ai.model_for.call(:project_plan)
    assert_equal Rails.application.config.x.ai.project_plan_model, Rails.application.config.x.ai.model_for.call(:milestone_proposal)
    assert_equal Rails.application.config.x.ai.project_plan_model, Rails.application.config.x.ai.model_for.call(:additional_milestone)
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

    assert_match(/5–8 meaningful milestones/, client.instructions)
    assert_match(/roughly 3–6 meaningful items per milestone/, client.instructions)
    assert_match(/meaningful product capability, substantial outcome, delivery checkpoint, or major phase/, client.instructions)
    assert_match(/instead of mirroring every requirements section/, client.instructions)
    assert_match(/implementation-neutral language/, client.instructions)
    assert_match(/Do not invent frameworks, libraries, branching strategies/, client.instructions)
    assert_match(/loading states.*accessibility.*testing.*security.*monitoring.*cross-cutting concerns/m, client.instructions)
    assert_match(/final launch\/readiness milestone/, client.instructions)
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

    assert_match(/cross-cutting concerns/, client.instructions)
    assert_match(/items within relevant milestones or launch\/readiness work/, client.instructions)
    assert_match(/implementation-neutral language/, client.instructions)
    assert_match(/do not invent technical choices/, client.instructions)
    assert_match(/do not force weak or tangential matches/, client.instructions)
    assert_match(/Reuse an existing broad milestone/, client.instructions)
    assert_match(/several remaining items form a coherent capability/, client.instructions)
    assert_match(/one sensible catch-all milestone/, client.instructions)
    assert_match(/Do not manufacture narrow one-item milestones/, client.instructions)
    assert_match(/work is already represented/, client.instructions)
    assert_match(/extract every distinct actionable item across every selected NOTE/, client.instructions)
    assert_match(/Every extracted actionable item must be accounted for exactly once/, client.instructions)
    assert_match(/small, tentative, technical, infrastructure-related, unrelated/, client.instructions)
    assert_match(/Preserve uncertainty/, client.instructions)
    assert_match(/purely conversational context or commentary/, client.instructions)
    assert_match(/without expanding one note into invented implementation work/, client.instructions)
    assert_match(/exact supplied milestone ID and milestone item ID/, client.instructions)
    assert_match(/milestone titles between 1 and 120 characters/, client.instructions)
    assert_match(/milestone items between 1 and 160 characters/, client.instructions)

    existing_schema = client.schema.dig(:properties, :existing_milestone_suggestions, :items)
    new_schema = client.schema.dig(:properties, :new_milestones, :items)
    assert_equal %w[actionable_note_items existing_milestone_suggestions new_milestones already_represented], client.schema.fetch(:required)
    assert_equal 1, existing_schema.dig(:properties, :items, :items, :properties, :source_item_ids, :minItems)
    assert_equal Ai::GenerateMilestoneProposal::ITEM_PATTERN, existing_schema.dig(:properties, :items, :items, :properties, :name, :pattern)
    assert_equal Ai::GenerateMilestoneProposal::TITLE_PATTERN, new_schema.dig(:properties, :name, :pattern)
    assert_equal Ai::GenerateMilestoneProposal::ITEM_PATTERN, new_schema.dig(:properties, :items, :items, :properties, :name, :pattern)
    assert_equal Ai::GenerateMilestoneProposal::MAX_OUTPUT_TOKENS, client.max_output_tokens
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

    assert_includes client.input, "NOTE 1"
    assert_includes client.input, "NOTE 2"
    assert_includes client.input, newer.body
    assert_includes client.input, older.body
    assert_not_includes client.input, unselected.body
    assert_operator client.input.index(newer.body), :<, client.input.index(older.body)
  end

  test "milestone proposal rejects oversized selected notes before quota or provider use" do
    project = projects(:public_website)
    notes = 4.times.map do |index|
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
    project = projects(:public_website)
    client = FakeClient.new({ "project_title" => nil, "milestones" => [] }, 0)

    assert_raises(Ai::InvalidResponseError) do
      Ai::GenerateProjectPlan.new(project: project, user: users(:one), requirements: "Too vague", client: client).call
    end

    assert project.ai_generations.last.failed?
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

    assert_equal "OpenAI returned an incomplete proposal. Please try again.", error.message
    assert project.ai_generations.last.failed?
  end
end
