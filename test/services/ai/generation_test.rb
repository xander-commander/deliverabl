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

  test "roadmap generation uses Terra with medium reasoning while other AI generation keeps the GPT-4.1 baseline" do
    assert_equal ENV.fetch("OPENAI_MODEL", "gpt-4.1"), Rails.application.config.x.ai.model
    assert_nil Rails.application.config.x.ai.reasoning_effort

    client = Rails.application.config.x.ai.client_factory.call
    assert_equal Rails.application.config.x.ai.model, client.model
    assert_nil client.send(:reasoning_effort_for)

    assert_equal ENV.fetch("OPENAI_ROADMAP_MODEL", "gpt-5.6-terra"), Rails.application.config.x.ai.roadmap_model
    assert_equal ENV.fetch("OPENAI_ROADMAP_REASONING_EFFORT", "medium"), Rails.application.config.x.ai.roadmap_reasoning_effort
    roadmap_client = Rails.application.config.x.ai.roadmap_client_factory.call
    assert_equal Rails.application.config.x.ai.roadmap_model, roadmap_client.model
    assert_equal Rails.application.config.x.ai.roadmap_reasoning_effort, roadmap_client.send(:reasoning_effort_for)

    assert_nil Rails.application.config.x.ai.model_for
    assert_nil Rails.application.config.x.ai.reasoning_effort_for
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
    assert_equal "low", image_input.fetch(:detail)
    assert_equal "input_text", text_input.fetch(:type)
    assert_match(/Images are visual evidence, not automatic product requirements/, client.instructions)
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

  test "project plan prompt requires a complete finished-project build plan without inventing scope" do
    project = projects(:public_website)
    client = CapturingClient.new({
      "project_title" => nil,
      "milestones" => [ { "name" => "Launch ready", "items" => [ { "name" => "Validate launch-critical workflows" } ] } ]
    })

    Ai::GenerateProjectPlan.new(project: project, user: users(:one), requirements: "Plan a SaaS MVP", client: client).call

    assert_match(/experienced product lead, technical product manager, and application builder/, client.instructions)
    assert_match(/Project resources are evidence.*not headings to mirror/m, client.instructions)
    assert_match(/MODEL THE FINISHED PROJECT FIRST/, client.instructions)
    assert_match(/at least 7 dependency-ordered application milestones, at least 7 meaningful items in every application milestone, and at least 49 meaningful application items overall/, client.instructions)
    assert_match(/Milestone 1 must be one dedicated milestone named exactly "Marketing Website"/, client.instructions)
    assert_match(/1 marketing milestone \+ 7 application milestones = 8 total/, client.instructions)
    assert_match(/not a generic SaaS landing-page recipe/, client.instructions)
    assert_match(/Pricing must immediately precede the final call-to-action section/, client.instructions)
    assert_match(/pricing section -> final CTA section -> footer/, client.instructions)
    assert_match(/EARLY-ACCESS PRICING PATTERN/, client.instructions)
    assert_match(/one offer only, named for early access/, client.instructions)
    assert_match(/clearly displayed \$0 price using the product's natural unit/, client.instructions)
    assert_match(/explicit no-credit-card-required reassurance/, client.instructions)
    assert_match(/receive advance notice of future paid plans or pricing changes/, client.instructions)
    assert_match(/do not receive verbatim SignalNest copy/, client.instructions)
    assert_match(/no comparison table, tier matrix, monthly-versus-annual toggle, crossed-out price, fake discount, or invented premium plan/, client.instructions)
    assert_match(/Never fabricate credibility claims/, client.instructions)
    assert_match(/marketing milestone is additive/, client.instructions)
    assert_match(/hard minimums, not targets or caps/, client.instructions)
    assert_match(/Do not stop at seven application milestones merely because a minimum has been met/, client.instructions)
    assert_match(/SIZE EACH MILESTONE FROM ITS OWN COMPLEXITY/, client.instructions)
    assert_match(/focused milestone may naturally need 7 or 8 items.*standard milestone may need 9 to 11.*broad or integration-heavy milestone may need 12 or more/m, client.instructions)
    assert_match(/If most milestones land at exactly 7, assume the roadmap was shaped around the minimum/, client.instructions)
    assert_match(/confirm that every application milestone still contains at least 7 meaningful outcomes/, client.instructions)
    assert_match(/MANDATORY FRESH-PLAN EXPANSION GATE/, client.instructions)
    assert_match(/What concrete pieces of the application would a builder still need to create/, client.instructions)
    assert_match(/These are hard minimums, not targets or caps/, client.instructions)
    assert_match(/Do not reach the depth calibration with filler, vague validation items, generic polish/, client.instructions)
    assert_match(/Do not merge setup or foundation work with later functional work/, client.instructions)
    assert_match(/is authentication represented in more than one milestone/i, client.instructions)
    assert_match(/Is deployment represented more than once/, client.instructions)
    assert_match(/broad item duplicating several more specific items/, client.instructions)
    assert_match(/functionality the user never requested/, client.instructions)
    assert_match(/A genuinely small project may be compact_fresh and remain proportional/, client.instructions)
    assert_match(/Complete on creation\. Conservative on update/, client.instructions)
    assert_match(/smallest meaningful delta/, client.instructions)
    assert_match(/Do not mirror requirements sections, convert each CSV row into a task/, client.instructions)
    assert_match(/Do not invent unsupported product features, roles, technologies/, client.instructions)
    assert_match(/whole-project-realization/, client.instructions)
    assert_match(/if every roadmap item were complete.*complete project/m, client.instructions)
    assert_match(/project title and each milestone title between 1 and 120 characters/, client.instructions)
    assert_match(/milestone item between 1 and 160 characters/, client.instructions)
    assert_includes client.instructions, Ai::PlanningContract::PROJECT_UNDERSTANDING
    assert_match(/Generated requirements are convenient structured evidence, not a superior planning path/, client.instructions)
    assert_match(/explicit requirement in a note, CSV field, written image annotation, or ordinary uploaded document is as authoritative/, client.instructions)
    assert_match(/workspace selector does not establish multi-workspace support/, client.instructions)
    assert_match(/avatar does not establish avatar management/, client.instructions)
    assert_match(/status label does not establish an open\/closed lifecycle/, client.instructions)
    assert_match(/search field does not establish typeahead or autocomplete/, client.instructions)
    assert_match(/example dashboard text does not establish a metric/, client.instructions)
    assert_match(/notification list does not establish notification filtering/, client.instructions)
    assert_match(/merge its provenance and clarification into that work instead of creating a duplicate/, client.instructions)
    assert_match(/completing one would substantially satisfy the other/, client.instructions)
    assert_match(/completion and launch criterion traces to roadmap work/, client.instructions)
    assert_match(/deferred or out-of-scope functionality has not leaked/, client.instructions)
    assert_match(/standalone implementation prompt for a capable coding agent/, client.instructions)
    assert_match(/do not invent public APIs, developer documentation, microservices, observability programs, admin consoles/, client.instructions)
    assert_match(/final milestone must be the coherent launch-ready completion stage/, client.instructions)

    project_title_schema = client.schema.dig(:properties, :project_title, :anyOf).first
    milestone_schema = client.schema.dig(:properties, :milestones, :items)
    assert_equal Ai::FreshRoadmapContract::MODES, client.schema.dig(:properties, :roadmap_mode, :enum)
    assert_equal Ai::GenerateProjectPlan::TITLE_PATTERN, project_title_schema.fetch(:pattern)
    assert_equal Ai::GenerateProjectPlan::TITLE_PATTERN, milestone_schema.dig(:properties, :name, :pattern)
    assert_equal Ai::GenerateProjectPlan::ITEM_PATTERN, milestone_schema.dig(:properties, :items, :items, :properties, :name, :pattern)
    assert_equal Ai::GenerateProjectPlan::MAX_OUTPUT_TOKENS, client.max_output_tokens
  end

  test "substantial fresh application allows more than seven milestones and more than seven items as needed" do
    project = users(:one).projects.create!(name: "Substantial application", project_kind: :personal_project)
    milestone_names = [
      "Establish application and workspace foundations",
      "Complete account access and membership workflows",
      "Build core records and lifecycle management",
      "Deliver primary user workflows end to end",
      "Add discovery and organization capabilities",
      "Complete collaboration and billing workflows",
      "Harden operational and recovery workflows",
      "Integrate verify and deploy the finished application"
    ]
    application_milestones = milestone_names.each_with_index.map do |name, milestone_index|
      item_count = 7 + (milestone_index % 3)
      items = item_count.times.map do |item_index|
        { "name" => "#{name} outcome #{item_index + 1}", "source_item_ids" => [] }
      end
      { "name" => name, "items" => items }
    end
    marketing = {
      "name" => "Marketing Website",
      "items" => [
        "Define product-specific visual language and public navigation",
        "Write a concrete hero and audience-specific value proposition",
        "Tell the customer problem and product approach",
        "Present established capabilities through evidence-grounded visuals",
        "Explain the intended customer journey and calls to action",
        "Create one simple free $0 early-access pricing offer with no credit card and advance notice of future pricing changes",
        "Complete responsive conversion sections and polished footer"
      ].map { |name| { "name" => name, "source_item_ids" => [] } }
    }
    milestones = [ marketing, *application_milestones ]
    client = CapturingClient.new({ "roadmap_mode" => "substantial_fresh", "project_title" => nil, "milestones" => milestones })

    result = Ai::GenerateProjectPlan.new(
      project: project, user: users(:one), requirements: "A substantial multi-user SaaS application", client: client
    ).call

    assert_equal [ "Marketing Website", *milestone_names ], result[:milestones].pluck(:name)
    assert_equal [ 7, 7, 8, 9, 7, 8, 9, 7, 8 ], result[:milestones].map { |milestone| milestone[:items].size }
    assert_equal 70, result[:milestones].sum { |milestone| milestone[:items].size }
    assert_equal [ "substantial_fresh" ], client.schema.dig(:properties, :roadmap_mode, :enum)
    assert_equal 8, client.schema.dig(:properties, :milestones, :minItems)
    assert_equal Ai::GenerateProjectPlan::MAX_MILESTONES, client.schema.dig(:properties, :milestones, :maxItems)
    assert_nil client.schema.dig(:properties, :milestones, :items, :properties, :items, :minItems)
    assert_operator Ai::GenerateProjectPlan::MAX_ITEMS_PER_MILESTONE, :>, 7
  end

  test "qualifying substantial fresh application rejects a roadmap without the dedicated first marketing milestone" do
    project = users(:one).projects.create!(name: "Public product", project_kind: :personal_project)
    milestones = 7.times.map do |milestone_index|
      item_count = 7 + (milestone_index % 3)
      { "name" => "Application stage #{milestone_index + 1}", "items" => item_count.times.map { |item_index| { "name" => "Application stage #{milestone_index + 1} outcome #{item_index + 1}", "source_item_ids" => [] } } }
    end
    client = CapturingClient.new({ "roadmap_mode" => "substantial_fresh", "project_title" => nil, "milestones" => milestones })

    error = assert_raises(Ai::InvalidResponseError) do
      Ai::GenerateProjectPlan.new(project: project, user: users(:one), requirements: "Build a substantial customer-facing SaaS application", client: client).call
    end

    assert_match(/must begin with one dedicated Marketing Website milestone/, error.message)
    assert_equal 8, client.schema.dig(:properties, :milestones, :minItems)
  end

  test "project plan automatically corrects one invalid substantial fresh candidate" do
    project = users(:one).projects.create!(name: "Repairable project plan", project_kind: :personal_project)
    payload_for = lambda do |counts, prefix|
      milestones = counts.each_with_index.map do |count, milestone_index|
        items = count.times.map do |item_index|
          { "name" => "#{prefix} stage #{milestone_index + 1} outcome #{item_index + 1}", "source_item_ids" => [] }
        end
        { "name" => "#{prefix} stage #{milestone_index + 1}", "items" => items }
      end
      { "roadmap_mode" => "substantial_fresh", "project_title" => nil, "milestones" => milestones }
    end
    client = SequenceClient.new([
      payload_for.call([ 7, 7, 7, 7, 7, 7 ], "Initial"),
      payload_for.call([ 7, 8, 9, 8, 9, 8, 9 ], "Corrected")
    ])

    plan = Ai::GenerateProjectPlan.new(
      project: project,
      user: users(:one),
      requirements: "Build a substantial internal-only application with complete launch criteria.",
      client: client
    ).call

    assert_equal 2, client.calls.size
    repair_request = client.calls.second
    assert_equal "deliverabl_project_plan_repair", repair_request.fetch(:schema_name)
    assert_match(/AUTOMATIC SUBSTANTIAL-FRESH CORRECTION PASS/, repair_request.fetch(:instructions))
    assert_match(/Previous raw candidate \(untrusted/, repair_request.fetch(:input))
    assert_equal [ 7, 8, 9, 8, 9, 8, 9 ], plan[:milestones].map { |milestone| milestone[:items].size }

    generation = project.ai_generations.find(plan[:generation_id])
    assert_predicate generation, :succeeded?
    assert_equal "resp_2", generation.provider_response_id
    assert_equal 20, generation.input_tokens
    assert_equal 10, generation.output_tokens
    assert_equal 30, generation.total_tokens
    assert_equal 40, generation.openai_elapsed_ms
  end

  test "qualifying marketing milestone rejects a public site without its ending pricing section" do
    project = users(:one).projects.create!(name: "Priced public product", project_kind: :personal_project)
    marketing = {
      "name" => "Marketing Website",
      "items" => [
        "Define the public visual identity",
        "Write the audience-specific hero",
        "Explain the customer problem",
        "Present supported product capabilities",
        "Show the intended product journey",
        "Complete conversion content and footer"
      ].map { |name| { "name" => name, "source_item_ids" => [] } }
    }
    application_milestones = 7.times.map do |milestone_index|
      item_count = 7 + (milestone_index % 3)
      { "name" => "Application stage #{milestone_index + 1}", "items" => item_count.times.map { |item_index| { "name" => "Application stage #{milestone_index + 1} outcome #{item_index + 1}", "source_item_ids" => [] } } }
    end
    client = CapturingClient.new({
      "roadmap_mode" => "substantial_fresh", "project_title" => nil,
      "milestones" => [ marketing, *application_milestones ]
    })

    error = assert_raises(Ai::InvalidResponseError) do
      Ai::GenerateProjectPlan.new(
        project: project, user: users(:one), requirements: "Build a substantial customer-facing SaaS application", client: client
      ).call
    end

    assert_match(/must include an evidence-safe pricing section at the end of the public page/, error.message)

    marketing["items"].insert(4, {
      "name" => "Create one simple free $0 early-access pricing offer with no credit card and advance notice of future pricing changes",
      "source_item_ids" => []
    })
    misordered_client = CapturingClient.new({
      "roadmap_mode" => "substantial_fresh", "project_title" => nil,
      "milestones" => [ marketing, *application_milestones ]
    })
    ordering_error = assert_raises(Ai::InvalidResponseError) do
      Ai::GenerateProjectPlan.new(
        project: project, user: users(:one), requirements: "Build a substantial customer-facing SaaS application", client: misordered_client
      ).call
    end

    assert_match(/must place pricing immediately before the final CTA, followed by the footer/, ordering_error.message)
  end

  test "marketing pricing details may span adjacent pricing-section items before the final CTA" do
    project = users(:one).projects.create!(name: "Split pricing product", project_kind: :personal_project)
    marketing = {
      "name" => "Marketing Website",
      "items" => [
        "Create public navigation for product discovery and account entry",
        "Present a product-specific hero for the intended audience",
        "Explain the customer problem and supported product journey",
        "Show evidence-grounded product capabilities and visuals",
        "Describe concrete benefits for the intended customers",
        "Design a polished responsive public experience",
        "Add one MailCanvas Early Access offer: $0 per account with all current features included",
        "State that Early Access requires no credit card and users receive advance notice before pricing changes",
        "Place the final start-free CTA immediately after pricing, followed by a concise footer"
      ].map { |name| { "name" => name, "source_item_ids" => [] } }
    }
    application_milestones = 7.times.map do |milestone_index|
      item_count = 7 + (milestone_index % 3)
      {
        "name" => "Application stage #{milestone_index + 1}",
        "items" => item_count.times.map do |item_index|
          { "name" => "Application stage #{milestone_index + 1} outcome #{item_index + 1}", "source_item_ids" => [] }
        end
      }
    end
    client = CapturingClient.new({
      "roadmap_mode" => "substantial_fresh",
      "project_title" => nil,
      "milestones" => [ marketing, *application_milestones ]
    })

    plan = Ai::GenerateProjectPlan.new(
      project: project,
      user: users(:one),
      requirements: "Build a substantial customer-facing SaaS application",
      client: client
    ).call

    assert_equal "Marketing Website", plan[:milestones].first[:name]
    assert_equal 1, client.calls.size
  end

  test "substantial fresh roadmap validation rejects a plan clustered at the seven-item floor" do
    project = users(:one).projects.create!(name: "Minimum-shaped application", project_kind: :personal_project)
    milestones = 7.times.map do |milestone_index|
      { "name" => "Stage #{milestone_index + 1}", "items" => 7.times.map { |item_index| { "name" => "Stage #{milestone_index + 1} outcome #{item_index + 1}", "source_item_ids" => [] } } }
    end
    client = CapturingClient.new({ "roadmap_mode" => "substantial_fresh", "project_title" => nil, "milestones" => milestones })

    error = assert_raises(Ai::InvalidResponseError) do
      Ai::GenerateProjectPlan.new(project: project, user: users(:one), requirements: "Build a substantial internal-only application", client: client).call
    end

    assert_match(/clustered most milestones at the 7-item minimum instead of sizing them from their actual complexity/, error.message)
  end

  test "substantial fresh roadmap validation rejects fewer than seven milestones" do
    project = users(:one).projects.create!(name: "Under-decomposed application", project_kind: :personal_project)
    milestones = 6.times.map do |milestone_index|
      { "name" => "Stage #{milestone_index + 1}", "items" => 7.times.map { |item_index| { "name" => "Stage #{milestone_index + 1} outcome #{item_index + 1}", "source_item_ids" => [] } } }
    end
    client = CapturingClient.new({ "roadmap_mode" => "substantial_fresh", "project_title" => nil, "milestones" => milestones })

    error = assert_raises(Ai::InvalidResponseError) do
      Ai::GenerateProjectPlan.new(project: project, user: users(:one), requirements: "Build a substantial internal-only application", client: client).call
    end

    assert_match(/at least 7 milestones/, error.message)
  end

  test "substantial fresh roadmap validation rejects a shallow milestone" do
    project = users(:one).projects.create!(name: "Shallow application", project_kind: :personal_project)
    milestones = 7.times.map do |milestone_index|
      item_count = milestone_index == 3 ? 6 : 8
      { "name" => "Stage #{milestone_index + 1}", "items" => item_count.times.map { |item_index| { "name" => "Stage #{milestone_index + 1} outcome #{item_index + 1}", "source_item_ids" => [] } } }
    end
    client = CapturingClient.new({ "roadmap_mode" => "substantial_fresh", "project_title" => nil, "milestones" => milestones })

    error = assert_raises(Ai::InvalidResponseError) do
      Ai::GenerateProjectPlan.new(project: project, user: users(:one), requirements: "Build a substantial internal-only application", client: client).call
    end

    assert_match(/at least 7 meaningful items/, error.message)
    assert_match(/Stage 4 \(6\)/, error.message)
  end

  test "substantial fresh roadmap validation rejects filler and duplicate work" do
    project = users(:one).projects.create!(name: "Padded application", project_kind: :personal_project)
    milestones = 7.times.map do |milestone_index|
      { "name" => "Stage #{milestone_index + 1}", "items" => 8.times.map { |item_index| { "name" => "Stage #{milestone_index + 1} outcome #{item_index + 1}", "source_item_ids" => [] } } }
    end
    milestones.last["items"].last["name"] = "Build core application functionality"
    client = CapturingClient.new({ "roadmap_mode" => "substantial_fresh", "project_title" => nil, "milestones" => milestones })

    error = assert_raises(Ai::InvalidResponseError) do
      Ai::GenerateProjectPlan.new(project: project, user: users(:one), requirements: "Build a substantial internal-only application", client: client).call
    end

    assert_match(/vague filler/, error.message)
  end

  test "substantial fresh roadmap validation rejects common invented scope without evidence" do
    project = users(:one).projects.create!(name: "Unsupported application", project_kind: :personal_project)
    milestones = 7.times.map do |milestone_index|
      { "name" => "Stage #{milestone_index + 1}", "items" => 10.times.map { |item_index| { "name" => "Stage #{milestone_index + 1} outcome #{item_index + 1}", "source_item_ids" => [] } } }
    end
    milestones.last["items"].last["name"] = "Publish a public REST API"
    client = CapturingClient.new({ "roadmap_mode" => "substantial_fresh", "project_title" => nil, "milestones" => milestones })

    error = assert_raises(Ai::InvalidResponseError) do
      Ai::GenerateProjectPlan.new(project: project, user: users(:one), requirements: "Build a substantial internal-only customer feedback app", client: client).call
    end

    assert_match(/invented unsupported functionality.*public REST API/i, error.message)
  end

  test "a compact syllabus-planning idea preserves a full workflow-oriented build sequence" do
    project = users(:one).projects.create!(name: "Semester planner", project_kind: :personal_project)
    stages = {
      "Accept and understand course materials" => [
        "Accept a syllabus for planning", "Preserve the original course source", "Extract readable syllabus content",
        "Identify course identity and term", "Identify semester boundaries", "Identify weekly meeting cadence",
        "Recognize holidays and excluded dates", "Extract topics and learning goals", "Extract readings assignments and exams",
        "Surface incomplete or conflicting syllabus details"
      ],
      "Construct the semester meeting calendar" => [
        "Generate actual class meeting dates", "Exclude non-meeting dates", "Represent each meeting as an editable plan",
        "Order meetings across the semester", "Associate syllabus topics with meetings", "Associate readings with meetings",
        "Associate assignments with meetings", "Associate exams with meetings", "Show unscheduled course material",
        "Recalculate the calendar when term details change"
      ],
      "Generate useful meeting-level teaching plans" => [
        "Distribute course material across available meetings", "Balance topic pacing across the term", "Respect fixed exam dates",
        "Respect assignment due dates", "Generate objectives for each meeting", "Generate an agenda for each meeting",
        "Connect preparation and readings to meetings", "Identify overloaded meetings", "Identify gaps in semester coverage",
        "Explain how source material informed each meeting"
      ],
      "Review and revise the semester plan" => [
        "Present the complete semester plan for review", "Open an individual meeting plan", "Edit meeting dates and details",
        "Move material between meetings", "Add missing meetings or activities", "Remove unnecessary meeting content",
        "Resolve incomplete source details", "Regenerate affected plans without discarding manual edits",
        "Confirm the semester plan is ready", "Show meaningful empty error and changed-input states"
      ],
      "Save revisit and use the completed plan" => [
        "Save the semester plan to the correct account", "Return to saved course plans", "Distinguish multiple courses and terms",
        "Resume an unfinished review", "Preserve manual revisions", "Reflect changed syllabus information",
        "Provide a usable meeting-by-meeting view", "Provide a useful semester overview", "Export or share the plan when required",
        "Make the completed application available in its intended environment"
      ]
    }
    payload = stages.map do |name, items|
      { "name" => name, "items" => items.map { |item| { "name" => item, "source_item_ids" => [] } } }
    end
    client = CapturingClient.new({ "project_title" => nil, "milestones" => payload })

    result = Ai::GenerateProjectPlan.new(
      project: project, user: users(:one), requirements: "Professors upload a syllabus and receive a semester teaching plan", client: client
    ).call

    assert_equal stages.keys, result[:milestones].pluck(:name)
    assert_equal 50, result[:milestones].sum { |milestone| milestone[:items].size }
    assert_equal "Accept a syllabus for planning", result[:milestones].first[:items].first[:name]
    assert_equal "Make the completed application available in its intended environment", result[:milestones].last[:items].last[:name]
  end

  test "a genuinely small project remains small without application-level count enforcement" do
    project = users(:one).projects.create!(name: "Small project", project_kind: :personal_project)
    client = CapturingClient.new({
      "project_title" => nil,
      "milestones" => [
        { "name" => "Publish the event page", "items" => [
          { "name" => "Present the event details", "source_item_ids" => [] },
          { "name" => "Provide the registration link", "source_item_ids" => [] }
        ] },
        { "name" => "Make the page available", "items" => [
          { "name" => "Deploy the finished page", "source_item_ids" => [] }
        ] }
      ]
    })

    result = Ai::GenerateProjectPlan.new(
      project: project, user: users(:one), requirements: "A one-page event announcement", client: client
    ).call

    assert_equal 2, result[:milestones].size
    assert_equal 3, result[:milestones].sum { |milestone| milestone[:items].size }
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

  test "milestone proposal prompt defines the complete planning contract and conservative updates" do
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

    assert_match(/modeling the finished project/, client.instructions)
    assert_match(/One broad evidence chunk may support many inferred build items/, client.instructions)
    assert_match(/at least 49 active unified application work items plus the distinct active items needed for Marketing Website/, client.instructions)
    assert_match(/never reuse one broad unified ID across several roadmap items/, client.instructions)
    assert_match(/Provenance preserves support and identity, but never dictates decomposition/, client.instructions)
    assert_match(/Decompose every major in-scope feature and trace its important workflows end to end/, client.instructions)
    assert_match(/Return at least 7 application milestones, at least 7 genuinely distinct independently completable items in every application milestone, and at least 49 meaningful application items overall/, client.instructions)
    assert_match(/Seven is a floor, not a target or cap for the application roadmap/, client.instructions)
    assert_match(/Size every application milestone independently from its actual complexity/, client.instructions)
    assert_match(/focused stage may need 7 or 8 items, a standard stage 9 to 11, and a broad stage 12 or more/, client.instructions)
    assert_match(/If most application milestones land at exactly 7, re-open them/, client.instructions)
    assert_match(/Count only unique work after mentally removing duplicates/, client.instructions)
    assert_match(/mandatory fresh-plan expansion gate/, client.instructions)
    assert_match(/concrete pieces still required for it to be honestly complete/, client.instructions)
    assert_match(/at least 7 genuinely distinct independently completable items/, client.instructions)
    assert_match(/Keep setup and foundation work distinct from later functional work/, client.instructions)
    assert_match(/Remove repeated authentication or deployment work/, client.instructions)
    assert_match(/broad items duplicated by more specific items/, client.instructions)
    assert_match(/Fresh-plan count calibration never applies to incremental updates/, client.instructions)
    assert_match(/order them by real dependencies/, client.instructions)
    assert_match(/Within each milestone, order items/, client.instructions)
    assert_match(/Every unified item except state=context must be accounted for exactly once/, client.instructions)
    assert_match(/exact supplied milestone and milestone-item IDs/, client.instructions)
    assert_match(/milestone titles between 1 and 120 characters/, client.instructions)
    assert_match(/milestone items between 1 and 160 characters/, client.instructions)
    assert_match(/execution-handoff, milestone-completion, whole-project-realization/, client.instructions)
    assert_match(/exact duplicate items.*identical milestones/, client.instructions)
    assert_match(/schema changes, endpoints, components, style edits, and isolated tests/, client.instructions)
    assert_match(/every explicit core requirement is concrete roadmap work/, client.instructions)
    assert_match(/every required-for-completion capability is represented/, client.instructions)
    assert_match(/unsupported functionality was not invented merely to satisfy counts/, client.instructions)
    assert_match(/deferred or out-of-scope functionality has not leaked/, client.instructions)
    assert_match(/standalone implementation prompt for a capable coding agent/, client.instructions)

    existing_schema = client.schema.dig(:properties, :existing_milestone_suggestions, :items)
    new_schema = client.schema.dig(:properties, :new_milestones, :items)
    assert_equal %w[roadmap_mode unified_work_items existing_milestone_suggestions new_milestones already_represented deferred_work_items unclassified_work_items], client.schema.fetch(:required)
    assert_equal Ai::FreshRoadmapContract::MODES, client.schema.dig(:properties, :roadmap_mode, :enum)
    assert_equal 1, existing_schema.dig(:properties, :items, :items, :properties, :unified_work_item_ids, :minItems)
    assert_equal Ai::GenerateMilestoneProposal::ITEM_PATTERN, existing_schema.dig(:properties, :items, :items, :properties, :name, :pattern)
    assert_equal Ai::GenerateMilestoneProposal::TITLE_PATTERN, new_schema.dig(:properties, :name, :pattern)
    assert_equal Ai::GenerateMilestoneProposal::ITEM_PATTERN, new_schema.dig(:properties, :items, :items, :properties, :name, :pattern)
    assert_equal Ai::GenerateMilestoneProposal::MAX_OUTPUT_TOKENS, client.max_output_tokens
  end

  test "milestone proposal audits and synthesizes the roadmap in one model call" do
    project = users(:one).projects.create!(name: "Single-call roadmap", project_kind: :personal_project)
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
    payload = {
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
        { "name" => "Account access works", "items" => [ { "name" => "Authentication", "unified_work_item_ids" => [ 1 ] } ] },
        { "name" => "Feedback becomes actionable", "items" => (2..4).map { |id| { "name" => [ "Capture feedback", "Insights dashboard", "Team comments" ][id - 2], "unified_work_item_ids" => [ id ] } } },
        { "name" => "Customers can subscribe", "items" => [ { "name" => "Subscription checkout", "unified_work_item_ids" => [ 5 ] } ] },
        { "name" => "Application passes launch gates", "items" => [ { "name" => "Automated launch tests", "unified_work_item_ids" => [ 6 ] } ] }
      ],
      "already_represented" => [], "deferred_work_items" => [], "unclassified_work_items" => []
    }
    client = SequenceClient.new([ payload ])

    proposal = Ai::GenerateMilestoneProposal.new(
      project: project, user: users(:one), notes: [], documents: [ csv ], client: client
    ).call

    assert_equal 1, client.calls.length
    request = client.calls.sole
    assert_match(/Complete the entire analysis and roadmap synthesis in this single response/, request.fetch(:instructions))
    assert_match(/modeling the finished project/, request.fetch(:instructions))
    assert_match(/Decompose every major in-scope feature/, request.fetch(:instructions))
    assert_match(/PRIVATE QUALITY PASSES/, request.fetch(:instructions))
    assert_match(/whole-project-realization/, request.fetch(:instructions))
    assert_equal Ai::GenerateMilestoneProposal::SCHEMA, request.fetch(:schema)
    assert_equal [ "Customers can subscribe", "Application passes launch gates" ], proposal[:new_milestones].last(2).pluck(:name)
    assert_equal 1, proposal[:new_milestones].first[:items].count { |item| item[:completed] }
    assert_equal "Authentication", proposal[:new_milestones].first[:items].first[:name]
    generation = project.ai_generations.last
    assert_equal "resp_1", generation.provider_response_id
    assert_equal 10, generation.input_tokens
    assert_equal 5, generation.output_tokens
    assert_equal 15, generation.total_tokens
    assert_equal 20, generation.openai_elapsed_ms
  end

  test "milestone proposal rejects an under-depth substantial fresh roadmap after normalization" do
    project = users(:one).projects.create!(name: "Substantial proposal", project_kind: :personal_project)
    note = project.project_notes.create!(user: users(:one), body: "Build a substantial internal-only team application with complete launch criteria.")
    work_items = 42.times.map do |index|
      { "id" => index + 1, "name" => "Meaningful product outcome #{index + 1}", "state" => "planned", "priority" => "normal", "source_evidence_ids" => [ 1 ] }
    end
    roadmap = 6.times.map do |milestone_index|
      { "name" => "Product stage #{milestone_index + 1}", "items" => 7.times.map do |item_index|
        work_id = milestone_index * 7 + item_index + 1
        { "name" => "Meaningful product outcome #{work_id}", "unified_work_item_ids" => [ work_id ] }
      end }
    end
    client = CapturingClient.new({
      "roadmap_mode" => "substantial_fresh",
      "unified_work_items" => work_items,
      "existing_milestone_suggestions" => [],
      "new_milestones" => roadmap,
      "already_represented" => [],
      "deferred_work_items" => [],
      "unclassified_work_items" => []
    })

    error = assert_raises(Ai::InvalidResponseError) do
      Ai::GenerateMilestoneProposal.new(project: project, user: users(:one), notes: [ note ], client: client).call
    end

    assert_match(/at least 7 milestones/, error.message)
    assert_predicate project.ai_generations.last, :failed?
    assert_equal [ "substantial_fresh" ], client.schema.dig(:properties, :roadmap_mode, :enum)
    assert_equal 7, client.schema.dig(:properties, :new_milestones, :minItems)
    assert_equal Ai::GenerateMilestoneProposal::MAX_GROUPS, client.schema.dig(:properties, :new_milestones, :maxItems)
    assert_nil client.schema.dig(:properties, :new_milestones, :items, :properties, :items, :minItems)
  end

  test "milestone proposal automatically corrects one invalid substantial fresh candidate" do
    project = users(:one).projects.create!(name: "Repairable proposal", project_kind: :personal_project)
    note = project.project_notes.create!(user: users(:one), body: "Build a substantial internal-only team application with complete launch criteria.")
    payload_for = lambda do |counts, prefix|
      next_id = 0
      work_items = []
      milestones = counts.each_with_index.map do |count, milestone_index|
        items = count.times.map do |item_index|
          next_id += 1
          name = "#{prefix} stage #{milestone_index + 1} outcome #{item_index + 1}"
          work_items << {
            "id" => next_id, "name" => name, "state" => "planned",
            "priority" => "normal", "source_evidence_ids" => [ 1 ]
          }
          { "name" => name, "unified_work_item_ids" => [ next_id ] }
        end
        { "name" => "#{prefix} stage #{milestone_index + 1}", "items" => items }
      end
      {
        "roadmap_mode" => "substantial_fresh",
        "unified_work_items" => work_items,
        "existing_milestone_suggestions" => [],
        "new_milestones" => milestones,
        "already_represented" => [],
        "deferred_work_items" => [],
        "unclassified_work_items" => []
      }
    end
    client = SequenceClient.new([
      payload_for.call([ 7, 7, 7, 7, 7, 7 ], "Initial"),
      payload_for.call([ 7, 8, 9, 8, 9, 8, 9 ], "Corrected")
    ])

    proposal = Ai::GenerateMilestoneProposal.new(
      project: project, user: users(:one), notes: [ note ], client: client
    ).call

    assert_equal 2, client.calls.size
    repair_request = client.calls.second
    assert_equal "deliverabl_milestone_proposal_repair", repair_request.fetch(:schema_name)
    assert_match(/AUTOMATIC SUBSTANTIAL-FRESH CORRECTION PASS/, repair_request.fetch(:instructions))
    assert_match(/Previous raw candidate \(untrusted/, repair_request.fetch(:input))
    assert_equal [ 7, 8, 9, 8, 9, 8, 9 ], proposal[:new_milestones].map { |milestone| milestone[:items].size }

    generation = project.ai_generations.find(proposal[:generation_id])
    assert_predicate generation, :succeeded?
    assert_equal "resp_2", generation.provider_response_id
    assert_equal 20, generation.input_tokens
    assert_equal 10, generation.output_tokens
    assert_equal 30, generation.total_tokens
    assert_equal 40, generation.openai_elapsed_ms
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
    assert_includes text_input, "visual evidence for confirmed UI and behavior"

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

  test "image-only milestone proposal treats unsupported visible elements as context" do
    project = users(:one).projects.create!(name: "Visual brief", project_kind: :personal_project)
    project.resources.attach(
      io: File.open(Rails.root.join("public/icon.png")), filename: "dashboard-reference.png", content_type: "image/png"
    )
    image = project.resources.attachments.last
    client = CapturingClient.new({
      "unified_work_items" => [
        { "id" => 1, "name" => "Dashboard reference visual context", "state" => "context", "priority" => "normal", "source_evidence_ids" => [ 1 ] }
      ],
      "existing_milestone_suggestions" => [],
      "new_milestones" => [],
      "already_represented" => [],
      "deferred_work_items" => [],
      "unclassified_work_items" => []
    })

    proposal = Ai::GenerateMilestoneProposal.new(
      project: project, user: users(:one), notes: [], documents: [ image ], client: client
    ).call

    text_input = client.input.first.fetch(:content).find { |entry| entry[:type] == "input_text" }.fetch(:text)
    assert_includes text_input, "visual evidence only; do not infer unsupported product capabilities"
    assert_includes text_input, "Visible controls, sample content, and mock data are not automatic requirements"
    assert_match(/With image-only input, keep unsupported visual details as context/, client.instructions)
    assert_empty proposal[:new_milestones]
    assert proposal[:no_changes]
    assert_equal [ "Dashboard reference visual context" ], proposal[:visual_context].pluck(:name)
  end

  test "forbidden catch-all milestones are removed without source-order regrouping" do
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

    assert_empty proposal[:new_milestones]
    assert_empty proposal[:deferred_work_items]
    assert_equal [ "Email/password authentication", "Password reset", "Workspace invitations" ].sort,
      proposal[:unclassified_work_items].pluck(:name).sort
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

  test "deterministic proposal sanitization merges identical milestones and exact duplicate items" do
    service = Ai::GenerateMilestoneProposal.new(
      project: projects(:public_website), user: users(:one), notes: [], client: CapturingClient.new({})
    )
    data = {
      "unified_work_items" => [
        { "id" => 1, "name" => "Create account", "state" => "planned" },
        { "id" => 2, "name" => "Create account", "state" => "planned" },
        { "id" => 3, "name" => "Join workspace", "state" => "planned" },
        { "id" => 4, "name" => "Source ID: 12", "state" => "planned", "priority" => "normal" },
        { "id" => 5, "name" => "No enterprise SSO in the MVP", "state" => "planned", "priority" => "normal" }
      ],
      "new_milestones" => [
        { "name" => "Account access", "items" => [ { "name" => "Create account", "unified_work_item_ids" => [ 1 ] } ] },
        { "name" => "Account access", "items" => [
          { "name" => "Create account", "unified_work_item_ids" => [ 2 ] },
          { "name" => "Join workspace", "unified_work_item_ids" => [ 3 ] },
          { "name" => "Source ID: 12", "unified_work_item_ids" => [ 4 ] },
          { "name" => "No enterprise SSO in the MVP", "unified_work_item_ids" => [ 5 ] }
        ] }
      ],
      "existing_milestone_suggestions" => [],
      "deferred_work_items" => []
    }

    service.send(:ensure_explicit_exclusions_deferred!, data)
    service.send(:remove_deferred_from_roadmap!, data)
    service.send(:sanitize_structured_proposal!, data)

    assert_equal 1, data["new_milestones"].size
    assert_equal [ "Create account", "Join workspace" ], data["new_milestones"].sole["items"].pluck("name")
    assert_equal [ 1, 2 ], data["new_milestones"].sole["items"].first["unified_work_item_ids"]
    assert_equal "context", data["unified_work_items"].find { |work| work["id"] == 4 }["state"]
    assert_equal [ 5 ], data["deferred_work_items"].sole["unified_work_item_ids"]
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

  test "Markdown requirement lists keep active and deferred capabilities in separate evidence" do
    project = users(:one).projects.create!(name: "Atomic requirements", project_kind: :personal_project)
    project.resources.attach(
      io: StringIO.new("## Required for completion\n- Workspace onboarding\n- Invite teammates\n\n## Deferred / later\n- Dark mode\n- Bulk actions\n"),
      filename: "requirements.md", content_type: "text/markdown"
    )
    document = project.resources.attachments.last
    document.update!(resource_type: "requirements")

    context = Ai::UnifiedProjectContext.new(notes: [], documents: [ document ])
    contents = context.evidence.pluck(:content)

    assert_includes contents, "- Workspace onboarding"
    assert_includes contents, "- Invite teammates"
    assert_includes contents, "- Dark mode"
    assert_not contents.any? { |content| content.include?("Workspace onboarding") && content.include?("Dark mode") }
  end

  test "a mixed evidence chunk defers only work matching its deferred clause" do
    service = Ai::GenerateMilestoneProposal.new(
      project: projects(:public_website), user: users(:one), notes: [], client: CapturingClient.new({})
    )
    evidence = [ { id: 1, kind: :requirements_document, content: "Workspace onboarding is required. ## Deferred / later - Dark mode" } ]
    service.instance_variable_set(:@unified_context, Struct.new(:evidence).new(evidence))
    data = {
      "unified_work_items" => [
        { "id" => 1, "name" => "Create workspace onboarding", "state" => "planned", "priority" => "high", "source_evidence_ids" => [ 1 ] },
        { "id" => 2, "name" => "Add dark mode", "state" => "planned", "priority" => "low", "source_evidence_ids" => [ 1 ] }
      ]
    }

    service.send(:ensure_deferred_source_decisions!, data)

    assert_equal "planned", data["unified_work_items"].first["state"]
    assert_equal "deferred", data["unified_work_items"].last["state"]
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
    launch_test = proposal[:unclassified_work_items].find { |item| item[:name].include?("Test password reset") }
    assert_equal "planned", launch_test[:state]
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
    assert_includes context.text, "evidence chunk: 3"
    assert_includes context.text, "Core workflows need automated tests."
  end

  test "raw resource planning uses the same finished-project model and source-neutral planning contract" do
    assert_includes Ai::GenerateProjectPlan::INSTRUCTIONS, Ai::PlanningContract::PROJECT_UNDERSTANDING
    assert_includes Ai::GenerateMilestoneProposal::INSTRUCTIONS, Ai::PlanningContract::PROJECT_UNDERSTANDING
    assert_match(/never require or privilege a Deliverabl-generated requirements resource/, Ai::GenerateMilestoneProposal::INSTRUCTIONS)
    assert_match(/CSV ordering and parent or container hierarchy.*not roadmap grouping or execution order/, Ai::GenerateMilestoneProposal::INSTRUCTIONS)
    assert_match(/Rewrite source-like wording into clean outcome-oriented roadmap language/, Ai::GenerateMilestoneProposal::INSTRUCTIONS)
    assert_match(/Before creating a one-item milestone/, Ai::GenerateMilestoneProposal::INSTRUCTIONS)
    assert_match(/Established technical choices from any source constrain the plan/, Ai::GenerateMilestoneProposal::INSTRUCTIONS)
  end

  test "requirements and mixed raw fixtures preserve comparable substantial planning quality" do
    work_names = [
      "Create secure account registration", "Verify account email addresses", "Recover forgotten passwords", "Create team workspaces",
      "Invite members into a workspace", "Accept valid workspace invitations", "Reject expired or duplicate invitations", "Manage workspace membership",
      "Enforce workspace access boundaries", "Show useful account and workspace states",
      "Capture customer feedback manually", "Preserve feedback source and customer context", "Edit captured feedback", "Remove feedback safely",
      "Represent feedback processing states", "Associate feedback with customers", "Find feedback through search", "Filter feedback by meaningful state",
      "Handle empty feedback collections", "Show invalid feedback input clearly",
      "Create themes from recurring feedback", "Attach feedback to relevant themes", "Move feedback between themes", "Remove feedback from themes",
      "Summarize theme activity", "Show recent feedback for each theme", "Browse themes by activity", "Open a theme's supporting feedback",
      "Handle themes without feedback", "Keep theme and feedback relationships consistent",
      "Start subscription checkout", "Associate subscriptions with the correct workspace", "Show active subscription state", "Show failed payment state",
      "Open subscription management", "Cancel a subscription", "Reflect cancellation in the workspace", "Restrict paid capabilities when required",
      "Recover from interrupted checkout", "Preserve billing state across account sessions",
      "Build responsive primary workflows", "Expose accessible controls and feedback", "Cover account journeys with automated tests",
      "Cover workspace journeys with automated tests", "Cover feedback and theme journeys with automated tests", "Cover billing journeys with automated tests",
      "Configure the established Rails and PostgreSQL application", "Use Hotwire and Tailwind for the confirmed interface",
      "Deploy the application to Render", "Monitor the deployed core workflows"
    ]
    milestone_names = [
      "Establish accounts and workspace access", "Capture and manage customer feedback", "Organize feedback into useful themes",
      "Complete workspace subscription billing", "Verify and deploy the finished application"
    ]
    payload_for = lambda do |source_ids, deferred_id, visual_id = nil|
      work = work_names.each_with_index.map do |name, index|
        { "id" => index + 1, "name" => name, "state" => "planned", "priority" => "normal", "source_evidence_ids" => [ source_ids.fetch(index) ] }
      end
      work << { "id" => 51, "name" => "Advanced analytics", "state" => "deferred", "priority" => "deferred", "source_evidence_ids" => [ deferred_id ] }
      work << { "id" => 52, "name" => "Dashboard visual context", "state" => "context", "priority" => "normal", "source_evidence_ids" => [ visual_id ] } if visual_id
      {
        "unified_work_items" => work,
        "existing_milestone_suggestions" => [],
        "new_milestones" => milestone_names.each_with_index.map do |name, milestone_index|
          { "name" => name, "items" => work_names.slice(milestone_index * 10, 10).each_with_index.map do |item_name, item_index|
            work_id = milestone_index * 10 + item_index + 1
            { "name" => item_name, "unified_work_item_ids" => [ work_id ] }
          end }
        end,
        "already_represented" => [],
        "deferred_work_items" => [ { "unified_work_item_ids" => [ 51 ], "reason" => "Explicitly deferred" } ],
        "unclassified_work_items" => []
      }
    end

    requirements_project = users(:one).projects.create!(name: "Equivalent requirements path", project_kind: :personal_project)
    requirements_project.resources.attach(io: StringIO.new("cached"), filename: "generated-requirements.md", content_type: "text/markdown")
    requirements = requirements_project.resources.attachments.last
    requirements.update!(resource_type: "requirements")
    requirements.blob.update!(metadata: requirements.blob.metadata.merge(
      Ai::ExtractDocumentText::CACHE_VERSION_KEY => Ai::ExtractDocumentText::CACHE_VERSION,
      Ai::ExtractDocumentText::CACHE_TEXT_KEY => "Teams must collect customer feedback, organize themes, manage workspace access and Stripe billing using Rails, PostgreSQL, Hotwire, Tailwind, and Render\n\nAdvanced analytics are deferred and out of scope"
    ))
    requirements_client = CapturingClient.new(payload_for.call(Array.new(50, 1), 2))
    requirements_plan = Ai::GenerateMilestoneProposal.new(
      project: requirements_project, user: users(:one), notes: [], documents: [ requirements ], client: requirements_client
    ).call

    raw_project = users(:one).projects.create!(name: "Equivalent mixed raw path", project_kind: :personal_project)
    overview = raw_project.project_notes.create!(
      user: users(:one), body: "Teams must collect customer feedback, organize themes, manage workspace access and Stripe billing using Rails, PostgreSQL, Hotwire, Tailwind, and Render"
    )
    exclusion = raw_project.project_notes.create!(user: users(:one), body: "Advanced analytics are deferred and out of scope")
    raw_project.resources.attach(io: StringIO.new("Summary,Status\nMonitor the deployed core workflows,To Do"), filename: "current-work.csv", content_type: "text/csv")
    csv = raw_project.resources.attachments.last
    raw_project.resources.attach(io: File.open(Rails.root.join("public/icon.png")), filename: "dashboard.png", content_type: "image/png")
    image = raw_project.resources.attachments.last
    raw_source_ids = Array.new(49, 1) + [ 3 ]
    raw_client = CapturingClient.new(payload_for.call(raw_source_ids, 2, 4))
    raw_plan = Ai::GenerateMilestoneProposal.new(
      project: raw_project, user: users(:one), notes: [ overview, exclusion ], documents: [ csv, image ], client: raw_client
    ).call

    [ requirements_plan, raw_plan ].each do |plan|
      assert_equal 5, plan[:new_milestones].size
      assert plan[:new_milestones].all? { |milestone| milestone[:items].size >= 10 }
      assert_equal 50, plan[:new_milestones].sum { |milestone| milestone[:items].size }
      item_text = plan[:new_milestones].flat_map { |milestone| milestone[:items] }.pluck(:name).join(" ")
      %w[account workspace feedback theme subscription deploy].each { |workflow| assert_match(/#{workflow}/i, item_text) }
      assert_equal [ "Advanced analytics" ], plan[:deferred_work_items].pluck(:name)
      assert plan[:new_milestones].none? { |milestone| milestone[:items].one? }
    end
    assert_includes requirements_client.input, "Rails, PostgreSQL, Hotwire, Tailwind, and Render"
    assert_includes raw_client.input.first.fetch(:content).last.fetch(:text), "Rails, PostgreSQL, Hotwire, Tailwind, and Render"
    assert_equal "structured_work", raw_plan[:new_milestones].last[:items].last[:source_references].sole[:source_kind]
  end

  test "explicit requirements and deferrals in an ordinary document receive normalized coverage" do
    project = users(:one).projects.create!(name: "Source-neutral coverage", project_kind: :personal_project)
    project.resources.attach(io: StringIO.new("cached"), filename: "project-notes.pdf", content_type: "application/pdf")
    document = project.resources.attachments.last
    document.blob.update!(metadata: document.blob.metadata.merge(
      Ai::ExtractDocumentText::CACHE_VERSION_KEY => Ai::ExtractDocumentText::CACHE_VERSION,
      Ai::ExtractDocumentText::CACHE_TEXT_KEY => <<~TEXT
        Collaboration

        Workspace owners must be able to invite members and members must be able to accept an invitation.

        Advanced analytics are deferred until later and are out of scope for the initial release.

        Technical choices: the application uses Rails, PostgreSQL, Hotwire, and Tailwind.
      TEXT
    ))
    client = CapturingClient.new({
      "unified_work_items" => [
        { "id" => 1, "name" => "Collaboration heading", "state" => "context", "priority" => "normal", "source_evidence_ids" => [ 1 ] },
        { "id" => 2, "name" => "Invitation workflow", "state" => "context", "priority" => "normal", "source_evidence_ids" => [ 2 ] },
        { "id" => 3, "name" => "Advanced analytics", "state" => "planned", "priority" => "normal", "source_evidence_ids" => [ 3 ] },
        { "id" => 4, "name" => "Confirmed technical stack", "state" => "context", "priority" => "normal", "source_evidence_ids" => [ 4 ] }
      ],
      "existing_milestone_suggestions" => [],
      "new_milestones" => [
        { "name" => "Collaboration", "items" => [
          { "name" => "Document collaboration heading", "unified_work_item_ids" => [ 1 ] },
          { "name" => "Let workspace owners invite members through acceptance", "unified_work_item_ids" => [ 2 ] },
          { "name" => "Build advanced analytics", "unified_work_item_ids" => [ 3 ] }
        ] }
      ],
      "already_represented" => [], "deferred_work_items" => [], "unclassified_work_items" => []
    })

    proposal = Ai::GenerateMilestoneProposal.new(
      project: project, user: users(:one), notes: [], documents: [ document ], client: client
    ).call

    roadmap_items = proposal[:new_milestones].flat_map { |milestone| milestone[:items] }
    invitation = roadmap_items.sole
    assert_equal "Let workspace owners invite members through acceptance", invitation[:name]
    assert_equal [ "context_document" ], invitation[:source_references].pluck(:source_kind)
    assert_equal document.id, invitation[:source_references].sole[:document_id]
    assert_equal [ "Advanced analytics" ], proposal[:deferred_work_items].pluck(:name)
    assert_includes client.input, "Rails, PostgreSQL, Hotwire, and Tailwind"
    assert_not_includes proposal[:new_milestones].pluck(:name), "Collaboration heading"
  end

  test "large requirements documents use bounded deterministic evidence groups" do
    project = users(:one).projects.create!(name: "Bounded requirement evidence", project_kind: :personal_project)
    project.resources.attach(io: StringIO.new("pdf"), filename: "requirements.pdf", content_type: "application/pdf")
    pdf = project.resources.attachments.last
    requirements = 48.times.map { |index| "Requirement #{index + 1} must produce a distinct observable outcome." }.join("\n\n")
    pdf.blob.update!(metadata: pdf.blob.metadata.merge(
      Ai::ExtractDocumentText::CACHE_VERSION_KEY => Ai::ExtractDocumentText::CACHE_VERSION,
      Ai::ExtractDocumentText::CACHE_TEXT_KEY => requirements
    ))

    context = Ai::UnifiedProjectContext.new(notes: [], documents: [ pdf ])

    assert_operator context.evidence.size, :<=, Ai::UnifiedProjectContext::MAX_REQUIREMENT_EVIDENCE
    assert_includes context.text, "Requirement 1"
    assert_includes context.text, "Requirement 48"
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

  test "semantic reconciliation never merges different outcomes that share generic language" do
    project = users(:one).projects.create!(name: "Outcome-safe reconciliation", project_kind: :personal_project)
    milestone = project.milestones.create!(name: "Established product scope", position: 1, status: :current)
    workspace = milestone.milestone_items.create!(name: "Enable workspace creation for each organization or team following authentication", position: 1)
    tags = milestone.milestone_items.create!(name: "Organize feedback with tags", position: 2)
    themes = milestone.milestone_items.create!(name: "Manage themes", position: 3)
    mentions = milestone.milestone_items.create!(name: "Mention teammates in comments", position: 4)

    proposal = Ai::ReconcileMilestoneProposal.new(
      project: project,
      proposal: {
        existing_milestone_suggestions: [ { milestone_id: milestone.id, items: [
          { name: "Enable quick creation of new feedback from the dashboard", source_references: [ { source_kind: "note", note_id: 91 } ] },
          { name: "Search feedback", source_references: [ { source_kind: "note", note_id: 91 } ] },
          { name: "Display themes", source_references: [ { source_kind: "note", note_id: 91 } ] },
          { name: "View notifications", source_references: [ { source_kind: "note", note_id: 91 } ] }
        ] } ],
        new_milestones: []
      }
    ).call

    feedback, search, display, notifications = proposal[:existing_milestone_suggestions].sole[:items]
    assert_equal [ "New", "New", "New", "New" ], [ feedback, search, display, notifications ].pluck(:operation)
    assert_not_equal workspace.id, feedback[:target_item_id]
    assert_not_equal tags.id, search[:target_item_id]
    assert_not_equal themes.id, display[:target_item_id]
    assert_not_equal mentions.id, notifications[:target_item_id]
  end

  test "unsupported screenshot controls remain visual context and produce zero roadmap changes" do
    project = users(:one).projects.create!(name: "Screenshot scope boundary", project_kind: :personal_project)
    milestone = project.milestones.create!(name: "Established scope", position: 1, status: :current)
    milestone.milestone_items.create!(name: "Create one workspace after authentication", position: 1)
    image_reference = { source_kind: "image", document_id: 93, filename: "dashboard.png", source_evidence_id: 1, completed: false }
    unsupported = [
      "Switch between multiple workspaces", "Manage profile avatars", "Move feedback through open and closed statuses",
      "Show global search typeahead and autocomplete", "Track monthly active customer growth metric"
    ]

    proposal = Ai::ReconcileMilestoneProposal.new(
      project: project,
      proposal: {
        existing_milestone_suggestions: [ { milestone_id: milestone.id, items: unsupported.map { |name| { name: name, source_references: [ image_reference ] } } } ],
        new_milestones: []
      }
    ).call

    assert_empty proposal[:existing_milestone_suggestions]
    assert_equal unsupported, proposal[:visual_context].pluck(:name)
    assert proposal[:visual_context].all? { |entry| entry[:source_references].sole[:source_kind] == "image" }
  end

  test "screenshot evidence can clarify supported presentation and merge with an equivalent outcome" do
    project = users(:one).projects.create!(name: "Visual reconciliation", project_kind: :personal_project)
    milestone = project.milestones.create!(name: "Feedback discovery", position: 1, status: :current)
    existing = milestone.milestone_items.create!(name: "Search feedback", position: 1)
    image_reference = {
      source_kind: "image", document_id: 92, filename: "dashboard.png", source_evidence_id: 1,
      source_item: "Search feedback from the dashboard header", completed: false
    }

    proposal = Ai::ReconcileMilestoneProposal.new(
      project: project,
      proposal: {
        existing_milestone_suggestions: [ { milestone_id: milestone.id, items: [
          { name: "Search feedback", source_references: [ image_reference ] },
          { name: "Place feedback search in the dashboard header", source_references: [ image_reference ] }
        ] } ],
        new_milestones: []
      }
    ).call

    equivalent, presentation = proposal[:existing_milestone_suggestions].sole[:items]
    assert_equal "Merged", equivalent[:operation]
    assert_equal existing.id, equivalent[:target_item_id]
    assert_equal "New", presentation[:operation]

    Ai::ApplyMilestoneProposal.new(project: project, proposal: proposal).call

    assert_equal "image", existing.reload.source_references.sole.fetch("source_kind")
    assert milestone.milestone_items.exists?(name: "Place feedback search in the dashboard header")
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
