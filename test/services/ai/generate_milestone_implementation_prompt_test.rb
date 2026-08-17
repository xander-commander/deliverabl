require "test_helper"

class Ai::GenerateMilestoneImplementationPromptTest < ActiveSupport::TestCase
  CapturingClient = Struct.new(:payload, :calls) do
    attr_reader :request

    def generate(**request)
      @request = request
      self.calls = calls.to_i + 1
      Ai::Client::Result.new(data: payload, response_id: "resp_milestone_prompt", model: "gpt-4.1", usage: { "total_tokens" => 321 })
    end
  end

  test "generates and persists one portable prompt from current project and ordered milestone context" do
    project = users(:one).projects.create!(
      name: "SignalNest",
      description: "A focused customer-feedback SaaS for product teams.",
      project_kind: :personal_project
    )
    project.project_notes.create!(user: users(:one), body: "Use Rails, PostgreSQL, Hotwire, Stimulus, and Tailwind. Defer search, billing, and deployment.")
    foundation = project.milestones.create!(name: "Application foundation", position: 1, status: :completed)
    foundation.milestone_items.create!(name: "Create workspace access", position: 1, completed: true)
    selected = project.milestones.create!(name: "Customers, feedback, and manual organization", position: 2, status: :current)
    selected.milestone_items.create!(name: "Create customer records", position: 1, completed: true)
    selected.milestone_items.create!(name: "Capture customer feedback", position: 2, completed: false)
    later = project.milestones.create!(name: "Search and collaboration", position: 3, status: :upcoming)
    later.milestone_items.create!(name: "Search all feedback", position: 1, completed: false)
    prompt = <<~PROMPT
      # Project
      SignalNest is a focused customer-feedback SaaS for product teams.

      # Current project state
      Before changing anything, inspect the existing application. Status is expected state, not guaranteed truth. Preserve working functionality and repair missing or broken expected work.

      # Milestone to implement
      Customers, feedback, and manual organization

      # Milestone work
      - Create customer records — expected complete; verify it.
      - Capture customer feedback — remaining work.

      # Out of scope
      Do not start search, collaboration, billing, or deployment.

      # Definition of done
      Verify the milestone works end-to-end without regressions.
    PROMPT
    client = CapturingClient.new({ "prompt" => prompt }, 0)

    result = Ai::GenerateMilestoneImplementationPrompt.new(project: project, milestone: selected, user: users(:one), client: client).call

    assert_equal 1, client.calls
    assert_equal prompt.strip, result.fetch("prompt")
    generation = project.ai_generations.find(result.fetch(:generation_id))
    assert_predicate generation, :succeeded?
    assert_predicate generation, :milestone_implementation_prompt?
    assert_equal selected.id, generation.request_payload.fetch("milestone_id")
    assert_equal prompt.strip, generation.result_payload.fetch("prompt")
    assert_equal [ project.project_notes.sole.id ], generation.source_note_ids

    input = client.request.fetch(:input)
    assert_includes input, "SignalNest"
    assert_includes input, "focused customer-feedback SaaS"
    assert_includes input, "Rails, PostgreSQL, Hotwire, Stimulus, and Tailwind"
    assert_includes input, "PREREQUISITE: Application foundation"
    assert_includes input, "SELECTED EXECUTION SCOPE: Customers, feedback, and manual organization"
    assert_includes input, "[expected complete] Create customer records"
    assert_includes input, "[remaining] Capture customer feedback"
    assert_includes input, "LATER — NOT EXECUTION SCOPE: Search and collaboration"
    assert_match(/status describes what is expected to exist.*inspection determines what actually exists/im, client.request.fetch(:instructions))
    assert_match(/never expose source filenames.*evidence IDs.*provenance/im, client.request.fetch(:instructions))
    assert_equal :milestone_implementation_prompt, client.request.fetch(:feature)
    assert_equal Ai::GenerateMilestoneImplementationPrompt::MAX_OUTPUT_TOKENS, client.request.fetch(:max_output_tokens)
  end

  test "regeneration reads updated project knowledge without changing roadmap" do
    project = users(:one).projects.create!(name: "Current context", project_kind: :personal_project)
    note = project.project_notes.create!(user: users(:one), body: "Original constraint")
    milestone = project.milestones.create!(name: "Core workflow", position: 1)
    milestone.milestone_items.create!(name: "Complete the workflow", position: 1)
    client = CapturingClient.new({ "prompt" => "Current implementation prompt" }, 0)
    original_roadmap = project.milestones.includes(:milestone_items).map { |item| [ item.attributes, item.milestone_items.map(&:attributes) ] }

    note.update!(body: "Latest authoritative constraint: remain mobile-first")
    Ai::GenerateMilestoneImplementationPrompt.new(project: project, milestone: milestone, user: users(:one), client: client).call

    assert_includes client.request.fetch(:input), "Latest authoritative constraint: remain mobile-first"
    assert_equal original_roadmap, project.reload.milestones.includes(:milestone_items).map { |item| [ item.attributes, item.milestone_items.map(&:attributes) ] }
  end
end
