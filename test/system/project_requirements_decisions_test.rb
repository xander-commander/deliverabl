require "application_system_test_case"

class ProjectRequirementsDecisionsTest < ApplicationSystemTestCase
  SequenceClient = Struct.new(:payloads, :calls) do
    def generate(**arguments)
      self.calls ||= []
      calls << arguments
      Ai::Client::Result.new(data: payloads.fetch(calls.length - 1), response_id: "resp_requirements_#{calls.length}")
    end
  end

  test "actual decision radios preserve resolved deferred and unanswered states" do
    project = users(:one).projects.create!(name: "Decision radio verification", project_kind: :personal_project)
    questions = {
      first: "Which review mode should the first workflow use?",
      another: "Which delivery mode should the second workflow use?",
      deferred: "Which access level should collaborators use?",
      unanswered: "Which notification channel should alerts use?"
    }
    initial = requirements_payload(questions)
    finalized = initial.slice(*Ai::GenerateRequirements::SECTION_KEYS).merge(
      "core_requirements" => [
        "The first workflow uses Guided review",
        "The second workflow uses Assisted delivery",
        "Collaborators have Basic access",
        "Alerts use Email notifications"
      ],
      "open_questions" => []
    )
    client = SequenceClient.new([ initial, finalized ])

    with_ai_client(client) do
      log_in
      visit new_project_project_requirements_path(project)
      fill_in_questionnaire
      click_button "Generate requirements"

      assert_text "4 decisions need your input"
      page.execute_script(<<~JS)
        window.skipSubmission = (event) => event.preventDefault()
        document.querySelector("form[action*='/project_requirements/resolve']").addEventListener("submit", window.skipSubmission)
      JS
      click_button "Skip and review draft"
      assert_no_selector "[role='status']", visible: true
      page.execute_script(%q(document.querySelector("form[action*='/project_requirements/resolve']").removeEventListener("submit", window.skipSubmission)))

      within decision_for(questions[:first]) do
        choose "Guided review"
      end
      within decision_for(questions[:another]) do
        choose "Assisted delivery"
      end
      within decision_for(questions[:deferred]) do
        choose "Basic access"
        choose "Decide later"
        assert_no_checked_field "Basic access"
        assert_checked_field "Decide later"
      end
      within decision_for(questions[:unanswered]) do
        assert_no_checked_field "Email notifications"
        assert_no_checked_field "Decide later"
      end
      click_button "Update requirements"
      assert_text "Your project requirements"
    end

    document = find("textarea[name='document']").value
    assert_includes document, "The first workflow uses Guided review"
    assert_includes document, "The second workflow uses Assisted delivery"
    assert_not_includes document, "Collaborators have Basic access"
    assert_not_includes document, "Alerts use Email notifications"
    assert_includes document, questions[:deferred]
    assert_includes document, questions[:unanswered]
    assert_not_includes document, questions[:first]
    assert_not_includes document, questions[:another]

    page.execute_script(<<~JS)
      window.regenerationSubmission = (event) => event.preventDefault()
      document.querySelector("form[action*='/project_requirements/save']").addEventListener("submit", window.regenerationSubmission)
    JS
    click_button "Regenerate"
    assert_no_selector "[data-generation-form-target='overlay']", visible: true
    assert_button "Regenerate", disabled: false
    assert_button "Save requirements", disabled: false

    submitted = JSON.parse(client.calls.second.fetch(:input)).fetch("decisions")
    assert_equal [
      { "id" => "first_workflow", "question" => questions[:first], "state" => "resolved", "response" => "Guided review" },
      { "id" => "second_workflow", "question" => questions[:another], "state" => "resolved", "response" => "Assisted delivery" },
      { "id" => "collaborator_access", "question" => questions[:deferred], "state" => "deferred", "response" => nil },
      { "id" => "alert_channel", "question" => questions[:unanswered], "state" => "deferred", "response" => nil }
    ], submitted
  end

  test "AI finalization shows loading immediately and prevents duplicate submission" do
    project = users(:one).projects.create!(name: "Finalization loading verification", project_kind: :personal_project)
    question = "Which review mode should the workflow use?"
    initial = requirements_payload(
      first: question,
      another: "Which delivery mode should the workflow use?",
      deferred: "Which access level should collaborators use?",
      unanswered: "Which notification channel should alerts use?"
    )
    client = SequenceClient.new([ initial ])

    with_ai_client(client) do
      log_in
      visit new_project_project_requirements_path(project)
      fill_in_questionnaire
      click_button "Generate requirements"
      assert_text "4 decisions need your input"
      within decision_for(question) { choose "Guided review" }
      page.execute_script(<<~JS)
        window.finalizationSubmission = (event) => {
          const form = event.currentTarget
          window.finalizationLoadingWasVisible = !form.querySelector("[data-generation-form-target='overlay']").hidden
          window.finalizationButtonWasDisabled = event.submitter.disabled
          event.preventDefault()
        }
        document.querySelector("form[action*='/project_requirements/resolve']").addEventListener("submit", window.finalizationSubmission)
      JS

      click_button "Update requirements"

      assert page.evaluate_script("window.finalizationLoadingWasVisible")
      assert page.evaluate_script("window.finalizationButtonWasDisabled")
      assert_no_selector "[data-generation-form-target='overlay']", visible: true
      assert_button "Update requirements", disabled: false
      assert_button "Skip and review draft", disabled: false
    end
  end

  test "a generated suggestion or Something else submits only the intended resolved answer" do
    project = users(:one).projects.create!(name: "Custom decision verification", project_kind: :personal_project)
    questions = {
      first: "Which review mode should the first workflow use?",
      another: "Which delivery mode should the second workflow use?",
      deferred: "Which access level should collaborators use?",
      unanswered: "Which notification channel should alerts use?"
    }
    initial = requirements_payload(questions)
    finalized = initial.slice(*Ai::GenerateRequirements::SECTION_KEYS).merge(
      "core_requirements" => [ "The first workflow uses a customer-led review" ],
      "open_questions" => questions.except(:first).values
    )
    client = SequenceClient.new([ initial, finalized ])

    with_ai_client(client) do
      log_in
      visit new_project_project_requirements_path(project)
      fill_in_questionnaire
      click_button "Generate requirements"

      within decision_for(questions[:first]) do
        choose "Something else"
        fill_in "Your answer", with: "Customer-led review"
      end
      within decision_for(questions[:another]) { choose "Decide later" }
      click_button "Update requirements"
      assert_text "Your project requirements"
    end

    submitted = JSON.parse(client.calls.second.fetch(:input)).fetch("decisions")
    assert_equal "resolved", submitted.first.fetch("state")
    assert_equal "Customer-led review", submitted.first.fetch("response")
    assert_equal "deferred", submitted.second.fetch("state")
    assert_nil submitted.second.fetch("response")
  end

  private

  def decision_for(question)
    find("[data-testid='requirements-decision']", text: question)
  end

  def fill_in_questionnaire
    fill_in "answers[building]", with: "A lightweight workflow tool"
    fill_in "answers[audience]", with: "Small product teams"
    fill_in "answers[problem]", with: "Work is difficult to coordinate"
    fill_in "answers[capabilities]", with: "Review work, deliver it, invite collaborators, and receive alerts"
    fill_in "answers[required_for_completion]", with: "The core workflows must work"
  end

  def log_in
    visit new_user_session_path
    fill_in "Email", with: users(:one).email
    fill_in "Password", with: "password123456789"
    click_button "Log in"
    assert_current_path dashboard_path
  end

  def requirements_payload(questions)
    {
      "project_overview" => "A lightweight workflow tool.",
      "target_users" => [ "Small product teams" ],
      "problem" => "Work is difficult to coordinate.",
      "goals" => [ "Coordinate work" ],
      "core_requirements" => [ "Users can review and deliver work" ],
      "key_workflows" => [ "A user reviews and delivers work" ],
      "required_for_completion" => [ "Review and delivery workflows" ],
      "later" => [],
      "constraints" => [],
      "completion_criteria" => [ "A user can complete both workflows" ],
      "open_questions" => questions.values,
      "decisions" => [
        { "id" => "first_workflow", "question" => questions[:first], "response_type" => "multiple_choice", "choices" => [ "Guided review", "Self-service review" ] },
        { "id" => "second_workflow", "question" => questions[:another], "response_type" => "multiple_choice", "choices" => [ "Standard delivery", "Assisted delivery" ] },
        { "id" => "collaborator_access", "question" => questions[:deferred], "response_type" => "multiple_choice", "choices" => [ "Basic access", "Editor access" ] },
        { "id" => "alert_channel", "question" => questions[:unanswered], "response_type" => "multiple_choice", "choices" => [ "Email notifications", "In-app notifications" ] }
      ]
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
