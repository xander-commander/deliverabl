require "application_system_test_case"

class GenerationFormLifecycleTest < ApplicationSystemTestCase
  SlowClient = Struct.new(:payload) do
    def generate(**)
      sleep 0.25
      Ai::Client::Result.new(data: payload, response_id: "resp_loading_lifecycle")
    end
  end

  FailingClient = Data.define(:message) do
    def generate(**)
      raise Ai::ProviderError, message
    end
  end

  test "milestone generation removes its loading overlay when the review navigation completes" do
    project = users(:one).projects.create!(name: "Loading lifecycle", project_kind: :personal_project)
    project.resources.attach(
      io: StringIO.new("Create team accounts and invite collaborators."),
      filename: "signalnest-requirements.md",
      content_type: "text/markdown"
    )
    requirements = project.resources.attachments.last
    requirements.update!(resource_type: "requirements")
    payload = {
      "actionable_note_items" => [
        { "id" => 1, "note_index" => 1, "text" => "Create team accounts" }
      ],
      "existing_milestone_suggestions" => [],
      "new_milestones" => [ {
        "name" => "Teams get started",
        "items" => [ { "name" => "Create team accounts", "source_item_ids" => [ 1 ] } ]
      } ],
      "already_represented" => []
    }

    with_ai_client(SlowClient.new(payload)) do
      log_in
      visit saved_project_project_requirements_path(project, resource_id: requirements.id)

      page.execute_script(<<~JS)
        window.captureGenerationSubmit = (event) => {
          const form = event.currentTarget
          window.loadingWasVisible = !form.querySelector("[data-generation-form-target='overlay']").hidden
          window.generationButtonWasDisabled = event.submitter.disabled
          event.preventDefault()
        }
        const form = document.querySelector("form[action*='/milestone_proposal']")
        form.addEventListener("submit", window.captureGenerationSubmit)
        window.addEventListener("pagehide", () => {
          const overlay = document.querySelector("[data-generation-form-target='overlay']")
          sessionStorage.setItem("generationOverlayHiddenOnPagehide", String(overlay.hidden))
        }, { once: true })
      JS

      click_button "Generate milestones from these requirements"
      assert page.evaluate_script("window.loadingWasVisible")
      assert page.evaluate_script("window.generationButtonWasDisabled")
      assert_no_selector "[data-generation-form-target='overlay']", visible: true
      assert_button "Generate milestones from these requirements", disabled: false

      page.execute_script(<<~JS)
        document.querySelector("form[action*='/milestone_proposal']")
          .removeEventListener("submit", window.captureGenerationSubmit)
      JS
      click_button "Generate milestones from these requirements"

      assert_text "Organize your selected sources"
      assert_no_selector "[data-generation-form-target='overlay']", visible: true
      assert_equal "true", page.evaluate_script("sessionStorage.getItem('generationOverlayHiddenOnPagehide')")
    end
  end

  test "failed milestone generation removes its loading overlay and permits retry" do
    project = users(:one).projects.create!(name: "Failed loading lifecycle", project_kind: :personal_project)
    project.resources.attach(
      io: StringIO.new("Create team accounts and invite collaborators."),
      filename: "signalnest-requirements.md",
      content_type: "text/markdown"
    )
    requirements = project.resources.attachments.last
    requirements.update!(resource_type: "requirements")
    message = "The generation service could not be reached. Please try again."

    with_ai_client(FailingClient.new(message)) do
      log_in
      visit saved_project_project_requirements_path(project, resource_id: requirements.id)
      click_button "Generate milestones from these requirements"

      assert_text message
      assert_no_selector "[data-generation-form-target='overlay']", visible: true
      find("[data-testid='milestone-planning-disclosure'] summary").click
      assert_field "proposal_document_#{requirements.id}", checked: true
      assert_selector "input[type='submit'][value^='Create milestones from 1']:not([disabled])"
    end
  end

  private

  def log_in
    visit new_user_session_path
    fill_in "Email", with: users(:one).email
    fill_in "Password", with: "password123456789"
    click_button "Log in"
    assert_current_path dashboard_path
  end

  def with_ai_client(client)
    original = Rails.application.config.x.ai.client_factory
    Rails.application.config.x.ai.client_factory = ->(**) { client }
    yield
  ensure
    Rails.application.config.x.ai.client_factory = original
  end
end
