require "test_helper"

class Ai::GenerateRequirementsTest < ActiveSupport::TestCase
  CapturingClient = Struct.new(:payload, :instructions, :input) do
    def generate(instructions:, input:, **)
      self.instructions = instructions
      self.input = input
      Ai::Client::Result.new(data: payload, response_id: "resp_requirements_service")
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
      answers: Ai::GenerateRequirements::QUESTIONS.keys.index_with { |key| key == :mvp ? "Not sure" : "Answer for #{key}" },
      client: client
    ).call

    assert_includes result[:document], "## Project overview"
    assert_includes result[:document], "## Open questions"
    assert_includes result[:document], "Which authentication method should be used?"
    assert_match(/Do not silently invent major features/, client.instructions)
    assert_includes client.input, "Are you building an MVP?\nNot sure"
    assert project.ai_generations.find(result[:generation_id]).requirements_generation?
  end

  test "surfaces only provider-identified material decisions and always supports deferring them" do
    project = projects(:public_website)
    payload = Ai::GenerateRequirements::SECTION_KEYS.index_with { |key| key.in?(%w[project_overview problem]) ? "SignalNest" : [] }
    payload["open_questions"] = []
    payload["decisions"] = [
      { "id" => "theme-mode", "question" => "How should themes work in the MVP", "response_type" => "multiple_choice", "choices" => [ "Manual only", "AI suggested", "Both" ] },
      { "id" => "launch_context", "question" => "What launch constraint matters most?", "response_type" => "free_text", "choices" => [] }
    ]
    client = CapturingClient.new(payload)

    result = Ai::GenerateRequirements.new(
      project: project,
      user: users(:one),
      answers: Ai::GenerateRequirements::QUESTIONS.keys.index_with { |key| key == :mvp ? "Yes" : "SignalNest answer" },
      client: client
    ).call

    assert_equal %w[theme_mode launch_context], result[:decisions].pluck("id")
    assert_equal %w[Manual\ only AI\ suggested Both], result[:decisions].first.fetch("choices")
    assert_includes result[:document], "How should themes work in the MVP?"
    assert_match(/small, useful set of decisions/, client.instructions)
    assert_match(/Do not create decisions for minor implementation details/, client.instructions)
    assert_match(/application always adds it/, client.instructions)
  end

  test "finalization confirms answered scope and preserves deferred open questions" do
    project = projects(:public_website)
    draft = Ai::GenerateRequirements::SECTION_KEYS.index_with { |key| key.in?(%w[project_overview problem]) ? "SignalNest" : [] }
    draft["open_questions"] = [ "How should themes work in the MVP?", "Should mentions send email notifications?" ]
    decisions = [
      { "id" => "themes", "question" => "How should themes work in the MVP?", "response_type" => "multiple_choice", "choices" => [ "Manual only", "AI suggested", "Both" ] },
      { "id" => "mention_notifications", "question" => "Should mentions send email notifications?", "response_type" => "multiple_choice", "choices" => [ "In-app only", "In-app + email" ] }
    ]
    payload = draft.deep_dup
    payload["mvp_must_haves"] = [ "Users manually create and organize themes" ]
    payload["open_questions"] = [] # Exercise the server-side deferred-question guard.
    client = CapturingClient.new(payload)

    result = Ai::FinalizeRequirements.new(
      project: project,
      user: users(:one),
      draft: draft,
      decisions: decisions,
      responses: { "themes" => "Manual only", "mention_notifications" => "Decide later" },
      client: client
    ).call

    assert_includes result[:document], "Users manually create and organize themes"
    assert_not_includes result[:document], "How should themes work in the MVP?"
    assert_includes result[:document], "Should mentions send email notifications?"
    assert_includes client.input, '"response": "Manual only"'
    assert_includes client.input, '"response": "Decide later"'
    assert_match(/explicitly unresolved/, client.instructions)
  end
end
