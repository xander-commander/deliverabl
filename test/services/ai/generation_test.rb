require "test_helper"

class Ai::GenerationTest < ActiveSupport::TestCase
  FakeClient = Struct.new(:payload, :calls) do
    def generate(**)
      self.calls += 1
      Ai::Client::Result.new(data: payload, response_id: "resp_test")
    end
  end

  CapturingClient = Struct.new(:payload, :input, :instructions, :schema) do
    def generate(input:, instructions:, schema:, **)
      self.input = input
      self.instructions = instructions
      self.schema = schema
      Ai::Client::Result.new(data: payload, response_id: "resp_file_test")
    end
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

  test "project plan prompt favors concise outcomes without inventing implementation details" do
    project = projects(:public_website)
    client = CapturingClient.new({
      "project_title" => nil,
      "milestones" => [ { "name" => "Launch ready", "items" => [ { "name" => "Validate launch-critical workflows" } ] } ]
    })

    Ai::GenerateProjectPlan.new(project: project, user: users(:one), requirements: "Plan a SaaS MVP", client: client).call

    assert_match(/5–8 meaningful milestones/, client.instructions)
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
  end

  test "milestone proposal prompt folds cross-cutting work into relevant milestones" do
    project = projects(:public_website)
    project.project_notes.create!(user: users(:one), body: "Add loading, empty, and error states")
    client = CapturingClient.new({
      "existing_milestone_suggestions" => [
        { "milestone_id" => milestones(:setup).id, "items" => [ { "name" => "Add loading, empty, and error states" } ] }
      ],
      "new_milestones" => []
    })

    Ai::GenerateMilestoneProposal.new(project: project, user: users(:one), client: client).call

    assert_match(/cross-cutting concerns/, client.instructions)
    assert_match(/items within relevant milestones or launch\/readiness work/, client.instructions)
    assert_match(/implementation-neutral language/, client.instructions)
    assert_match(/do not invent technical choices/, client.instructions)
    assert_match(/milestone titles between 1 and 120 characters/, client.instructions)
    assert_match(/milestone items between 1 and 160 characters/, client.instructions)

    existing_schema = client.schema.dig(:properties, :existing_milestone_suggestions, :items)
    new_schema = client.schema.dig(:properties, :new_milestones, :items)
    assert_equal Ai::GenerateMilestoneProposal::ITEM_PATTERN, existing_schema.dig(:properties, :items, :items, :properties, :name, :pattern)
    assert_equal Ai::GenerateMilestoneProposal::TITLE_PATTERN, new_schema.dig(:properties, :name, :pattern)
    assert_equal Ai::GenerateMilestoneProposal::ITEM_PATTERN, new_schema.dig(:properties, :items, :items, :properties, :name, :pattern)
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
    project.project_notes.create!(user: users(:one), body: "Prepare the launch email")
    foreign_milestone = projects(:private_app).milestones.create!(name: "Foreign", position: 99)
    client = FakeClient.new({
      "existing_milestone_suggestions" => [
        { "milestone_id" => foreign_milestone.id, "items" => [ { "name" => "Must not cross projects" } ] },
        { "milestone_id" => milestones(:setup).id, "items" => [ { "name" => "Write launch email" } ] }
      ],
      "new_milestones" => []
    }, 0)

    proposal = Ai::GenerateMilestoneProposal.new(project: project, user: users(:one), client: client).call

    assert_equal [ milestones(:setup).id ], proposal[:existing_milestone_suggestions].pluck(:milestone_id)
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
