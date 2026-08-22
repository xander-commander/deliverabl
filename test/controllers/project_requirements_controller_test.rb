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

  ErrorClient = Struct.new(:message) do
    def generate(**)
      raise Ai::ProviderError, message
    end
  end

  FakeGithubReadmeClient = Struct.new(:created_files) do
    def repository_file(*)
      raise Github::Client::NotFound, "not found"
    end

    def create_file(_installation, _owner, _name, path, content:, message:)
      self.created_files = Array(created_files) << { path: path, content: content, message: message }
      { "content" => { "path" => path } }
    end
  end

  test "dedicated upload explicitly marks requirements" do
    sign_in users(:one)
    project = users(:one).projects.create!(name: "Upload requirements path")

    get friendly_project_url(project.creator.username, project.slug)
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
    assert_select "input[name='document_ids[]'][value='#{attachment.id}'][form='milestone-proposal-form']"
  end

  test "a generic PDF is not treated as requirements even when its filename says requirements" do
    sign_in users(:one)
    project = users(:one).projects.create!(name: "No filename guessing")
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
    assert_select "[data-testid='requirements-resource-badge']", count: 0
  end

  test "creator can generate review edit and save requirements before milestone planning" do
    sign_in users(:one)
    project = users(:one).projects.create!(name: "Idea requirements path")
    client = FakeClient.new(requirements_payload, 0)

    get new_project_project_requirements_url(project)
    assert_response :success
    assert_select "textarea[name='answers[building]'][required]"
    assert_select "textarea[name='answers[required_for_completion]'][required]"
    assert_select "body", text: /What features, workflows, or capabilities need to exist for you to consider this project complete\?/
    assert_select "fieldset[data-controller='build-method']" do
      assert_select "legend", text: /How are you planning to build this/
      assert_select "input[name='answers[build_method]']", count: 4
      assert_select "[data-build-method='I’m coding it myself'][hidden] textarea[disabled]", count: 4
      assert_select "[data-build-method='I’m using an AI / no-code builder'][hidden]" do
        assert_select "select[name='answers[no_code_builder]'][disabled] option", text: "Lovable"
        assert_select "option", text: "Base44"
      end
      assert_select "[data-build-method='Someone else is building it'][hidden] textarea[disabled]", count: 1
    end
    assert_select "form[data-controller='generation-form']" do
      assert_select "input[value='Generate requirements'][data-generation-form-target='button']"
      assert_select "[data-generation-form-target='overlay'][hidden]", text: /Generating your requirements/
    end

    with_ai_client(client) do
      post project_project_requirements_url(project), params: { answers: answers }
    end

    assert_response :success
    assert_select "h1", text: "Your project requirements"
    assert_select "textarea[name='document']", text: /## Project overview.*## Open questions/m
    assert_select "form[data-controller='generation-form']" do
      assert_select "button[formaction='#{project_project_requirements_path(project)}'][data-generation-form-target='button']", text: "Regenerate"
      assert_select "[data-generation-form-target='overlay'][hidden]", text: /Regenerating your requirements/
      assert_select "input[value='Save requirements']:not([data-generation-form-target])"
    end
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
    assert_select "form[action='#{project_milestone_proposal_path(project)}'][data-controller='generation-form']" do
      assert_select "input[name='document_ids[]'][value='#{attachment.id}']"
      assert_select "input[value='Generate milestones from these requirements'][data-generation-form-target='button']"
      assert_select "[data-generation-form-target='overlay'][hidden]", text: /Building your milestone plan/
    end

    get friendly_project_url(project.creator.username, project.slug)
    assert_select "[data-testid='requirements-resource-badge']", text: "Requirements"
    assert_select "input[name='document_ids[]'][value='#{attachment.id}'][form='milestone-proposal-form']"
  end

  test "repository-first ordering initializes README when generated requirements are saved" do
    user = users(:one)
    sign_in user
    project = user.projects.create!(name: "Repository First")
    installation = user.github_installations.create!(
      installation_id: 9_001,
      account_id: 9_002,
      account_login: "alex-gh",
      account_type: "User",
      repository_selection: "all",
      permissions: { "contents" => "write" }
    )
    repository = project.create_github_repository!(
      github_installation: installation,
      repository_id: 9_003,
      owner: "alex-gh",
      name: "repository-first",
      html_url: "https://github.com/alex-gh/repository-first",
      private: true
    )
    generation = project.ai_generations.create!(
      user: user,
      feature: :requirements_generation,
      status: :succeeded,
      generated_at: Time.current,
      completed_at: Time.current
    )
    document = <<~MARKDOWN
      ## Project overview

      Repository First helps teams turn finalized plans into durable project documentation.

      ## Core requirements

      - Teams review and publish project plans
    MARKDOWN
    github_client = FakeGithubReadmeClient.new

    with_github_client(github_client) do
      post save_project_project_requirements_url(project), params: { generation_id: generation.id, document: document, answers: answers }
    end

    assert_predicate repository.reload, :readme_status_initialized?
    assert_equal 1, github_client.created_files.size
    assert_includes github_client.created_files.sole.fetch(:content), "Repository First helps teams"
  end

  test "saving requirements on a fresh autonomous project starts the build" do
    user = users(:one)
    sign_in user
    project = user.projects.create!(name: "Autonomous Kickoff", autonomous_build_enabled: true)
    installation = user.github_installations.create!(
      installation_id: 9_101, account_id: 9_102, account_login: "alex-gh", account_type: "User",
      repository_selection: "all", permissions: { "contents" => "write" }
    )
    project.create_github_repository!(
      github_installation: installation, repository_id: 9_103, owner: "alex-gh",
      name: "autonomous-kickoff", html_url: "https://github.com/alex-gh/autonomous-kickoff", private: true
    )
    generation = project.ai_generations.create!(user: user, feature: :requirements_generation, status: :succeeded, generated_at: Time.current, completed_at: Time.current)
    document = "## Project overview\n\nAn autonomous kickoff test project.\n"

    assert_enqueued_with(job: Autonomous::RunPhaseJob) do
      with_github_client(FakeGithubReadmeClient.new) do
        post save_project_project_requirements_url(project), params: { generation_id: generation.id, document: document, answers: answers }
      end
    end

    build = project.reload.autonomous_build
    assert build.present?
    assert build.preparing?
  end

  test "saving requirements does not start a second build once one already exists" do
    user = users(:one)
    sign_in user
    project = user.projects.create!(name: "Already Building", autonomous_build_enabled: true)
    project.create_autonomous_build!(state: :generating_requirements, phase_started_at: Time.current, phase_updated_at: Time.current)
    generation = project.ai_generations.create!(user: user, feature: :requirements_generation, status: :succeeded, generated_at: Time.current, completed_at: Time.current)
    document = "## Project overview\n\nAlready has a build.\n"

    assert_no_difference -> { AutonomousBuild.count } do
      post save_project_project_requirements_url(project), params: { generation_id: generation.id, document: document, answers: answers }
    end
  end

  test "failed requirements generation returns to an enabled recoverable form" do
    sign_in users(:one)
    project = users(:one).projects.create!(name: "Recoverable requirements generation")

    with_ai_client(ErrorClient.new("Generation is temporarily unavailable.")) do
      post project_project_requirements_url(project), params: { answers: answers }
    end

    assert_response :unprocessable_content
    assert_select "body", text: /Generation is temporarily unavailable/
    assert_select "form[data-controller='generation-form']" do
      assert_select "input[value='Generate requirements'][data-generation-form-target='button']:not([disabled])"
      assert_select "[data-generation-form-target='overlay'][hidden]"
    end
  end

  test "fresh SignalNest generation with material unresolved questions routes to decisions" do
    sign_in users(:one)
    project = users(:one).projects.create!(name: "SignalNest fresh flow")
    initial = requirements_payload.merge(
      "project_overview" => "SignalNest turns scattered feedback into organized product insight.",
      "open_questions" => [
        "What billing model and payment methods should the project support?",
        "How should tags and themes work?",
        "What form should the theme summary take?",
        "Are there future privacy or compliance considerations?"
      ],
      "decisions" => []
    )
    identified = {
      "decisions" => [
        { "id" => "billing_model", "question" => "Which billing model should the project use?", "response_type" => "multiple_choice", "choices" => [ "Subscription-based payments", "One-time payments" ] },
        { "id" => "theme_workflow", "question" => "How should themes be created?", "response_type" => "multiple_choice", "choices" => [ "Manual only", "AI suggested", "Both" ] }
      ]
    }
    client = SequenceClient.new([ initial, identified ])

    with_ai_client(client) do
      post project_project_requirements_url(project), params: { answers: signal_nest_answers }
    end

    assert_response :success
    assert_select "h1", text: "2 decisions need your input"
    assert_select "[data-testid='requirements-decision']", count: 2
    assert_select "input[type='radio'][value='Subscription-based payments']"
    assert_select "form[action='#{resolve_project_project_requirements_path(project)}'][data-controller='generation-form']" do
      assert_select "input[name='answers[building]'][value='#{signal_nest_answers.fetch(:building)}']"
      assert_select "button[formaction='#{project_project_requirements_path(project)}'][data-generation-form-target='button'][data-generation-form-title='Regenerating your requirements']", text: "Regenerate"
      assert_select "[data-generation-form-target='overlay'][hidden]", text: /Finalizing your requirements/
    end
    assert_equal 2, client.calls.size
  end

  test "SignalNest decisions update saved requirements while deferred scope reaches milestone planning unresolved" do
    sign_in users(:one)
    project = users(:one).projects.create!(name: "SignalNest")
    initial = requirements_payload.merge(
      "project_overview" => "SignalNest turns feedback into themes.",
      "open_questions" => [ "How should themes work in the project?", "Should mentions send email notifications?" ],
      "decisions" => [
        { "id" => "themes", "question" => "How should themes work in the project?", "response_type" => "multiple_choice", "choices" => [ "Manual only", "AI suggested", "Both" ] },
        { "id" => "mention_notifications", "question" => "Should mentions send email notifications?", "response_type" => "multiple_choice", "choices" => [ "In-app only", "In-app + email" ] },
        { "id" => "retention", "question" => "How long should feedback be retained?", "response_type" => "free_text", "choices" => [] }
      ]
    )
    finalized = initial.slice(*Ai::GenerateRequirements::SECTION_KEYS)
    finalized["required_for_completion"] = [ *finalized["required_for_completion"], "Users manually create and organize themes" ]
    finalized["core_requirements"] = [ *finalized["core_requirements"], "Mentions use in-app only notifications" ]
    finalized["key_workflows"] = [ *finalized["key_workflows"], "A teammate receives an in-app only mention" ]
    finalized["required_for_completion"] << "In-app only mention notifications"
    finalized["completion_criteria"] = [ *finalized["completion_criteria"], "In-app only mention notifications work" ]
    finalized["open_questions"] = []
    requirements_client = SequenceClient.new([ initial, finalized ])

    with_ai_client(requirements_client) do
      post project_project_requirements_url(project), params: { answers: answers }
      assert_response :success
      assert_select "h1", text: "3 decisions need your input"
      assert_select "[data-testid='requirements-decision']", count: 3
      assert_select "input[type='radio'][value='Manual only']"
      assert_select "input[type='radio'][name='decision_selection[themes]'][value='__deferred__']"
      assert_select "input[type='radio'][name='decision_selection[mention_notifications]'][value='__deferred__']"
      assert_select "input[type='radio'][name='decision_selection[retention]'][value='__deferred__']"
      assert_select "input[type='radio'][name='decision_selection[themes]'][value='__custom__']"
      assert_select "input[name='decision_custom[themes]'][disabled]"
      assert_select "button", text: "Skip and review draft"
      assert_select "form[data-controller='generation-form']" do
        assert_select "input[value='Update requirements'][data-generation-form-target='button']"
        assert_select "button", text: "Skip and review draft"
        assert_select "button[formaction='#{project_project_requirements_path(project)}'][data-generation-form-target='button']", text: "Regenerate"
        assert_select "[data-generation-form-target='overlay'][hidden]", text: /Finalizing your requirements/
      end

      draft = css_select("input[name='draft']").first["value"]
      decisions = css_select("input[name='decisions']").first["value"]
      first_generation = project.ai_generations.last
      post resolve_project_project_requirements_url(project), params: {
        generation_id: first_generation.id,
        draft: draft,
        decisions: decisions,
        answers: answers,
        decision_responses: { themes: "Manual only", mention_notifications: "In-app only" },
        decision_deferred: { mention_notifications: "1", retention: "1" }
      }
    end

    assert_response :success
    assert_select "h1", text: "Your project requirements"
    document = css_select("textarea[name='document']").first.text
    assert_includes document, "Users manually create and organize themes"
    assert_not_includes document, "How should themes work in the project?"
    assert_includes document, "Should mentions send email notifications?"
    assert_includes document, "How long should feedback be retained?"
    assert_not_includes document, "in-app only"
    assert_not_includes document, "In-app only"
    submitted_decisions = JSON.parse(requirements_client.calls.second.fetch(:input)).fetch("decisions")
    assert_equal "resolved", submitted_decisions.first.fetch("state")
    assert_equal "Manual only", submitted_decisions.first.fetch("response")
    assert_equal "deferred", submitted_decisions.second.fetch("state")
    assert_nil submitted_decisions.second.fetch("response")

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
    assert_not_includes milestone_input, "How should themes work in the project?"
  end

  test "decision step can be skipped without resolving open questions" do
    sign_in users(:one)
    project = users(:one).projects.create!(name: "Skipped decisions")
    payload = requirements_payload.merge("decisions" => [
      { "id" => "auth", "question" => "How should clients authenticate?", "response_type" => "multiple_choice", "choices" => [ "Magic link", "Password" ] }
    ])
    client = FakeClient.new(payload, 0)

    with_forgery_protection do
      get new_project_project_requirements_url(project)
      questionnaire_token = css_select("form[action='#{project_project_requirements_path(project)}'] input[name='authenticity_token']").first["value"]
      with_ai_client(client) do
        post project_project_requirements_url(project), params: { authenticity_token: questionnaire_token, answers: answers }
      end
      draft = css_select("input[name='draft']").first["value"]
      decisions = css_select("input[name='decisions']").first["value"]
      skip_token = css_select("form[action='#{resolve_project_project_requirements_path(project)}'] input[name='authenticity_token']").first["value"]
      generation = project.ai_generations.last

      assert_no_difference("project.ai_generations.count") do
        post skip_decisions_project_project_requirements_url(project), params: {
          authenticity_token: skip_token,
          generation_id: generation.id,
          draft: draft,
          decisions: decisions,
          answers: answers
        }
      end
    end

    assert_response :success
    assert_select "textarea[name='document']", text: /How should clients authenticate\?/
  end

  private

  def with_github_client(fake)
    original_new = Github::Client.method(:new)
    Github::Client.define_singleton_method(:new) { |*| fake }
    yield
  ensure
    Github::Client.define_singleton_method(:new, original_new)
  end

  def answers
    {
      building: "A lightweight client feedback portal",
      audience: "Freelance designers and their clients",
      problem: "Feedback is scattered across email and chat",
      capabilities: "Share work, comment, and approve a version",
      required_for_completion: "Upload an image, leave comments, and approve it",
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
      "required_for_completion" => [ "Image upload", "Comments", "Approval" ],
      "later" => [ "Video annotations", "Integrations" ],
      "constraints" => [ "Use plain language for non-technical clients" ],
      "completion_criteria" => [ "A client can approve shared work" ],
      "open_questions" => [ "How should clients authenticate?" ]
    }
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

  def with_ai_client(client)
    original = Rails.application.config.x.ai.client_factory
    Rails.application.config.x.ai.client_factory = ->(**) { client }
    yield
  ensure
    Rails.application.config.x.ai.client_factory = original
  end

  def with_forgery_protection
    previous = ActionController::Base.allow_forgery_protection
    ActionController::Base.allow_forgery_protection = true
    yield
  ensure
    ActionController::Base.allow_forgery_protection = previous
  end
end
