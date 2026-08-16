require "test_helper"

class ProjectRequirementsControllerTest < ActionDispatch::IntegrationTest
  FakeClient = Struct.new(:payload, :calls) do
    def generate(**)
      self.calls = calls.to_i + 1
      Ai::Client::Result.new(data: payload, response_id: "resp_requirements_test")
    end
  end

  SequenceClient = Struct.new(:payloads, :calls) do
    def generate(**arguments)
      self.calls ||= []
      calls << arguments
      Ai::Client::Result.new(data: payloads.fetch(calls.length - 1), response_id: "resp_requirements_#{calls.length}")
    end
  end

  test "dedicated upload explicitly marks requirements and hides the generator card" do
    sign_in users(:one)
    project = users(:one).projects.create!(name: "Upload requirements path", project_kind: :personal_project)

    get friendly_project_url(project.creator.username, project.slug)
    assert_select "[data-testid='requirements-generator-card']"
    assert_select "label[for='requirements_document']", text: "Upload requirements"

    upload = fixture_file_upload("project-requirements.pdf", "application/pdf", binary: true)
    assert_difference("project.resources.count", 1) do
      post upload_project_project_requirements_url(project), params: { requirements_document: upload }
    end

    attachment = project.reload.resources.attachments.last
    assert_equal "requirements", attachment.resource_type
    assert_predicate project, :has_requirements?

    get friendly_project_url(project.creator.username, project.slug)
    assert_select "[data-testid='requirements-resource-badge']", text: "Requirements"
    assert_select "[data-testid='requirements-generator-card']", count: 0
    assert_select "input[name='document_ids[]'][value='#{attachment.id}'][form='milestone-proposal-form']"
  end

  test "a generic PDF is not treated as requirements even when its filename says requirements" do
    sign_in users(:one)
    project = users(:one).projects.create!(name: "No filename guessing", project_kind: :personal_project)
    project.resources.attach(
      io: File.open(Rails.root.join("test/fixtures/files/project-requirements.pdf")),
      filename: "definitely-requirements.pdf",
      content_type: "application/pdf"
    )

    assert_not project.reload.has_requirements?
    attachment = project.resources.attachments.last
    assert_equal "context", attachment.resource_type
    attachment.blob.update!(metadata: attachment.blob.metadata.merge(
      Ai::ExtractDocumentText::CACHE_VERSION_KEY => Ai::ExtractDocumentText::CACHE_VERSION,
      Ai::ExtractDocumentText::CACHE_TEXT_KEY => "Generic supporting context"
    ))
    context = Ai::UnifiedProjectContext.new(notes: [], documents: [ attachment ])
    assert_includes context.text, "kind: context_document"
    assert_not_includes context.text, "kind: requirements_document"
    get friendly_project_url(project.creator.username, project.slug)
    assert_select "[data-testid='requirements-generator-card']"
    assert_select "[data-testid='requirements-resource-badge']", count: 0
  end

  test "creator can generate review edit and save requirements before milestone planning" do
    sign_in users(:one)
    project = users(:one).projects.create!(name: "Idea requirements path", project_kind: :personal_project)
    client = FakeClient.new(requirements_payload, 0)

    get new_project_project_requirements_url(project)
    assert_response :success
    assert_select "textarea[name='answers[building]'][required]"
    assert_select "input[name='answers[mvp]'][value='Not sure'][required]"

    with_ai_client(client) do
      post project_project_requirements_url(project), params: { answers: answers }
    end

    assert_response :success
    assert_select "h1", text: "Your project requirements"
    assert_select "textarea[name='document']", text: /## Project overview.*## Open questions/m
    assert_select "button[formaction='#{project_project_requirements_path(project)}']", text: "Regenerate"
    assert_select "button[formaction='#{change_answers_project_project_requirements_path(project)}']", text: "Change answers"
    generation = project.ai_generations.last
    assert_predicate generation, :requirements_generation?
    assert_nil generation.applied_at

    edited = "## Project overview\n\nAn edited requirements document.\n\n## Open questions\n\n- Confirm launch timing."
    assert_difference("project.resources.count", 1) do
      post save_project_project_requirements_url(project), params: {
        generation_id: generation.id,
        document: edited,
        answers: answers
      }
    end

    attachment = project.reload.resources.attachments.last
    assert_redirected_to saved_project_project_requirements_url(project, resource_id: attachment.id)
    assert Project.requirements_resource?(attachment)
    assert_equal "text/markdown", attachment.content_type
    assert_equal edited, attachment.download
    assert project.ai_generations.find(generation.id).applied_at.present?

    follow_redirect!
    assert_select "form[action='#{project_milestone_proposal_path(project)}'] input[name='document_ids[]'][value='#{attachment.id}']"
    assert_select "button", text: "Generate milestones from these requirements"

    get friendly_project_url(project.creator.username, project.slug)
    assert_select "[data-testid='requirements-generator-card']", count: 0
    assert_select "[data-testid='requirements-resource-badge']", text: "Requirements"
    assert_select "input[name='document_ids[]'][value='#{attachment.id}'][form='milestone-proposal-form']"
  end

  test "SignalNest decisions update saved requirements while deferred scope reaches milestone planning unresolved" do
    sign_in users(:one)
    project = users(:one).projects.create!(name: "SignalNest", project_kind: :personal_project)
    initial = requirements_payload.merge(
      "project_overview" => "SignalNest turns feedback into themes.",
      "open_questions" => [ "How should themes work in the MVP?", "Should mentions send email notifications?" ],
      "decisions" => [
        { "id" => "themes", "question" => "How should themes work in the MVP?", "response_type" => "multiple_choice", "choices" => [ "Manual only", "AI suggested", "Both" ] },
        { "id" => "mention_notifications", "question" => "Should mentions send email notifications?", "response_type" => "multiple_choice", "choices" => [ "In-app only", "In-app + email" ] },
        { "id" => "retention", "question" => "How long should feedback be retained?", "response_type" => "free_text", "choices" => [] }
      ]
    )
    finalized = initial.slice(*Ai::GenerateRequirements::SECTION_KEYS)
    finalized["mvp_must_haves"] = [ *finalized["mvp_must_haves"], "Users manually create and organize themes" ]
    finalized["open_questions"] = []
    requirements_client = SequenceClient.new([ initial, finalized ])

    with_ai_client(requirements_client) do
      post project_project_requirements_url(project), params: { answers: answers }
      assert_response :success
      assert_select "h1", text: "3 decisions need your input"
      assert_select "[data-testid='requirements-decision']", count: 3
      assert_select "input[type='radio'][value='Manual only']"
      assert_select "input[type='radio'][value='Decide later']", count: 2
      assert_select "input[type='checkbox'][name='decision_deferred[retention]']"
      assert_select "button", text: "Skip and review draft"

      draft = css_select("input[name='draft']").first["value"]
      decisions = css_select("input[name='decisions']").first["value"]
      first_generation = project.ai_generations.last
      post resolve_project_project_requirements_url(project), params: {
        generation_id: first_generation.id,
        draft: draft,
        decisions: decisions,
        answers: answers,
        decision_responses: { themes: "Manual only", mention_notifications: "Decide later" },
        decision_deferred: { retention: "1" }
      }
    end

    assert_response :success
    assert_select "h1", text: "Your project requirements"
    document = css_select("textarea[name='document']").first.text
    assert_includes document, "Users manually create and organize themes"
    assert_not_includes document, "How should themes work in the MVP?"
    assert_includes document, "Should mentions send email notifications?"
    assert_includes document, "How long should feedback be retained?"

    final_generation = project.ai_generations.last
    post save_project_project_requirements_url(project), params: { generation_id: final_generation.id, document: document, answers: answers }
    attachment = project.reload.resources.attachments.last
    assert_redirected_to saved_project_project_requirements_url(project, resource_id: attachment.id)

    milestone_client = SequenceClient.new([ {
      "actionable_note_items" => [ { "id" => 1, "note_index" => 1, "text" => "Users manually create and organize themes" } ],
      "existing_milestone_suggestions" => [],
      "new_milestones" => [ { "name" => "Theme organization works", "items" => [ { "name" => "Create and organize themes manually", "source_item_ids" => [ 1 ] } ] } ],
      "already_represented" => []
    } ])
    Ai::GenerateMilestoneProposal.new(project: project, user: users(:one), notes: [], documents: [ attachment ], client: milestone_client).call
    milestone_input = milestone_client.calls.first.fetch(:input)
    assert_includes milestone_input, "Users manually create and organize themes"
    assert_includes milestone_input, "Should mentions send email notifications?"
    assert_not_includes milestone_input, "How should themes work in the MVP?"
  end

  test "decision step can be skipped without resolving open questions" do
    sign_in users(:one)
    project = users(:one).projects.create!(name: "Skipped decisions", project_kind: :personal_project)
    payload = requirements_payload.merge("decisions" => [
      { "id" => "auth", "question" => "How should clients authenticate?", "response_type" => "multiple_choice", "choices" => [ "Magic link", "Password" ] }
    ])
    client = FakeClient.new(payload, 0)

    with_ai_client(client) do
      post project_project_requirements_url(project), params: { answers: answers }
    end
    draft = css_select("input[name='draft']").first["value"]
    decisions = css_select("input[name='decisions']").first["value"]
    generation = project.ai_generations.last

    assert_no_difference("project.ai_generations.count") do
      post skip_decisions_project_project_requirements_url(project), params: {
        generation_id: generation.id, draft: draft, decisions: decisions, answers: answers
      }
    end

    assert_response :success
    assert_select "textarea[name='document']", text: /How should clients authenticate\?/
  end

  private

  def answers
    {
      building: "A lightweight client feedback portal",
      audience: "Freelance designers and their clients",
      problem: "Feedback is scattered across email and chat",
      capabilities: "Share work, comment, and approve a version",
      mvp: "Yes",
      first_version: "Upload an image, leave comments, and approve it",
      later: "Video annotations and integrations",
      additional_context: "Keep it simple for non-technical clients"
    }
  end

  def requirements_payload
    {
      "project_overview" => "A simple portal for reviewing design work.",
      "target_users" => [ "Freelance designers", "Their clients" ],
      "problem" => "Feedback is scattered across email and chat.",
      "goals" => [ "Keep review feedback in one place" ],
      "core_requirements" => [ "Designers can upload an image", "Clients can comment and approve" ],
      "key_workflows" => [ "Designer shares work; client reviews and approves it" ],
      "mvp_must_haves" => [ "Image upload", "Comments", "Approval" ],
      "later" => [ "Video annotations", "Integrations" ],
      "constraints" => [ "Use plain language for non-technical clients" ],
      "completion_criteria" => [ "A client can approve shared work" ],
      "open_questions" => [ "How should clients authenticate?" ]
    }
  end

  def with_ai_client(client)
    original = Rails.application.config.x.ai.client_factory
    Rails.application.config.x.ai.client_factory = ->(**) { client }
    yield
  ensure
    Rails.application.config.x.ai.client_factory = original
  end
end
