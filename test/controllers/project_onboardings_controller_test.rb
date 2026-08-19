require "test_helper"

class ProjectOnboardingsControllerTest < ActionDispatch::IntegrationTest
  setup do
    users(:one).github_installations.create!(installation_id: 50_001, account_id: 60_001, account_login: "one-github", account_type: "User", repository_selection: "all", permissions: { "administration" => "write", "contents" => "write" })
  end

  include ActiveJob::TestHelper

  setup do
    @user = users(:one)
    @project = @user.projects.create!(name: "Guided setup", project_kind: :personal_project)
    sign_in @user
  end

  test "new project enters optional requirements setup without creating another project" do
    assert_difference("Project.count", 1) do
      post projects_url, params: { project: { name: "Fresh onboarding", project_kind: "personal_project", role_type: "developer" } }
    end
    project = @user.projects.find_by!(name: "Fresh onboarding")

    assert_redirected_to project_onboarding_url(project)
    follow_redirect!
    assert_select "[data-testid='project-onboarding'][data-step='requirements']"
    assert_select "h1", text: "Would you like Deliverabl to help create project requirements?"
    assert_select "a[href='#{requirements_project_onboarding_path(project)}']", text: "Generate requirements"

    assert_no_difference("Project.count") do
      get project_onboarding_url(project)
      get project_onboarding_url(project)
    end
  end

  test "requirements action uses the existing requirements generator" do
    get requirements_project_onboarding_url(@project)

    assert_redirected_to new_project_project_requirements_url(@project)
    follow_redirect!
    assert_select "h1", text: "Tell us what you’re building"
  end

  test "requirements save continues to Jira without offering milestone generation" do
    get requirements_project_onboarding_url(@project)
    generation = @project.ai_generations.create!(user: @user, feature: :requirements_generation, status: :succeeded, generated_at: Time.current)

    assert_difference("@project.resources.count", 1) do
      post save_project_project_requirements_url(@project), params: { generation_id: generation.id, document: "# Requirements\n\nShip the guided setup." }
    end

    assert_redirected_to project_onboarding_url(@project)
    follow_redirect!
    assert_select "[data-testid='project-onboarding'][data-step='jira']"
    assert_select "h1", text: "Do you have existing project work in Jira you’d like to bring in?"
    assert_select "input[value='Generate milestones']", count: 0
  end

  test "skipping requirements reaches Jira and uses the existing importer" do
    get project_onboarding_url(@project, step: "jira")

    assert_select "[data-testid='project-onboarding'][data-step='jira']"
    assert_select "h1", text: "Do you have existing project work in Jira you’d like to bring in?"
    assert_select "a[href='#{jira_project_onboarding_path(@project)}']", text: "Import from Jira"

    get jira_project_onboarding_url(@project)
    assert_redirected_to project_jira_import_url(@project)
  end

  test "successful Jira import continues to Notion without offering milestone generation" do
    get jira_project_onboarding_url(@project)
    upload = fixture_file_upload("jira-export.csv", "text/csv")

    post project_jira_import_url(@project), params: { jira_csv: upload }

    assert_redirected_to project_onboarding_url(@project)
    follow_redirect!
    assert_select "[data-testid='project-onboarding'][data-step='notion']"
    assert_select "h1", text: "Do you have project work or notes in Notion you’d like to bring in?"
    assert_select "input[value='Generate milestones']", count: 0
  end

  test "Notion step uses the dedicated importer and skip reaches general resources" do
    get project_onboarding_url(@project, step: "notion")

    assert_select "[data-testid='project-onboarding'][data-step='notion']"
    assert_select "a[href='#{notion_project_onboarding_path(@project)}']", text: "Import from Notion"
    assert_select "a[href='#{project_onboarding_path(@project, step: 'upload')}']", text: "Not now"

    get notion_project_onboarding_url(@project)
    assert_redirected_to project_notion_import_url(@project)
  end

  test "successful Notion import continues to general resources" do
    get notion_project_onboarding_url(@project)

    post project_notion_import_url(@project), params: { notion_export: fixture_file_upload("jira-export.csv", "text/csv") }

    assert_redirected_to project_onboarding_url(@project)
    follow_redirect!
    assert_select "[data-testid='project-onboarding'][data-step='upload']"
    assert_select "input[value='Generate milestones']", count: 0
  end

  test "skipping requirements Jira and Notion reaches project resource upload" do
    get project_onboarding_url(@project, step: "upload")

    assert_select "[data-testid='project-onboarding'][data-step='upload']"
    assert_select "h1", text: "Do you have any other project files, screenshots, photos, or resources you’d like to add?"
    assert_select "form[action='#{upload_project_onboarding_path(@project)}']" do
      assert_select "input[name='project[resources][]'][type='file'][multiple]"
    end
  end

  test "successful onboarding upload attaches normal resources and continues to notes" do
    upload = fixture_file_upload("jira-export.csv", "text/csv")

    assert_difference([ "@project.resources.count", "@project.project_activities.count" ], 1) do
      post upload_project_onboarding_url(@project), params: { project: { resources: [ upload ] } }
    end

    assert_redirected_to project_onboarding_url(@project)
    follow_redirect!
    assert_select "[data-testid='project-onboarding'][data-step='notes']"
    assert_select "h1", text: "Want to add anything else about the project?"
    assert_select "input[value='Generate milestones']", count: 0
  end

  test "notes step saves through project notes and refresh does not repeat the write" do
    get project_onboarding_url(@project, step: "notes")
    assert_select "h1", text: "Want to add anything else about the project?"
    assert_select "textarea[name='project_note[body]']"

    assert_difference("@project.project_notes.count", 1) do
      post note_project_onboarding_url(@project), params: { project_note: { body: "Launch with a small beta group." } }
    end
    assert_redirected_to project_onboarding_url(@project)
    follow_redirect!
    assert_select "h1", text: "Ready to build your roadmap?"
    assert_select "input[value='Generate milestones']"

    assert_no_difference("@project.project_notes.count") do
      get project_onboarding_url(@project)
    end
  end

  test "skip setup and milestone not now both finish on a usable project" do
    post finish_project_onboarding_url(@project)

    assert_redirected_to friendly_project_url(@user.username, @project.slug)
    follow_redirect!
    assert_select "h1", text: @project.name
    assert_select "form[data-turbo-frame='project-workspace'] textarea[name='project_note[body]']"
  end

  test "generate milestones queues the existing background roadmap flow with all accumulated context" do
    @project.resources.attach(io: StringIO.new("# Requirements\n\nShip the guided setup."), filename: "requirements.md", content_type: "text/markdown")
    requirements = @project.resources.attachments.last
    requirements.update!(resource_type: "requirements")
    @project.resources.attach(io: StringIO.new("Task,Status\nImport work,Done"), filename: "notion.csv", content_type: "text/csv")
    notion = @project.resources.attachments.last
    notion.update!(resource_type: "notion_import")
    @project.resources.attach(io: File.open(Rails.root.join("public/icon.png")), filename: "reference.png", content_type: "image/png")
    image = @project.resources.attachments.last
    note = @project.project_notes.create!(user: @user, body: "Launch with a small beta group.")

    get project_onboarding_url(@project, step: "milestones")

    assert_enqueued_with(job: GenerateProjectPlanJob) do
      post generate_milestones_project_onboarding_url(@project)
    end

    assert_redirected_to friendly_project_url(@user.username, @project.slug)
    generation = @project.ai_generations.pending.project_plan.last
    assert_equal [ note.id ], generation.source_note_ids
    assert_equal [ note.id ], generation.request_payload["note_ids"]
    assert_equal [ requirements.id, notion.id, image.id ].sort, generation.source_document_ids.sort
    assert_equal [ requirements.id, notion.id, image.id ].sort, generation.request_payload["document_ids"].sort
    assert_includes generation.request_payload["requirements"], "Project name: Guided setup"
    follow_redirect!
    assert_select "turbo-frame#roadmap-generation-status [data-testid='roadmap-generating']"
  end

  test "users can skip every optional source step and reach the final roadmap question" do
    %w[requirements jira notion upload notes milestones].each do |step|
      get project_onboarding_url(@project, step: step)
      assert_response :success
      assert_select "[data-testid='project-onboarding'][data-step='#{step}']"
    end

    assert_select "h1", text: "Ready to build your roadmap?"
    assert_select "input[value='Generate milestones']"
    assert_select "button", text: "Go to project"
  end

  test "the existing roadmap retry keeps onboarding note context" do
    note = @project.project_notes.create!(user: @user, body: "Keep the beta intentionally small.")
    failed = @project.ai_generations.create!(
      user: @user,
      feature: :project_plan,
      status: :failed,
      generated_at: Time.current,
      completed_at: Time.current,
      source_note_ids: [ note.id ],
      request_payload: { "requirements" => "", "document_ids" => [], "note_ids" => [ note.id ] }
    )

    assert_enqueued_with(job: GenerateProjectPlanJob) do
      post retry_project_project_plan_url(@project), params: { generation_id: failed.id }
    end

    retried = @project.ai_generations.pending.project_plan.last
    assert_equal [ note.id ], retried.source_note_ids
    assert_equal [ note.id ], retried.request_payload["note_ids"]
  end

  test "another user cannot access or mutate onboarding" do
    sign_out @user
    sign_in users(:two)

    get project_onboarding_url(@project)
    assert_response :not_found
    assert_no_difference("@project.project_notes.count") do
      post note_project_onboarding_url(@project), params: { project_note: { body: "Not allowed" } }
    end
    assert_response :not_found
  end
end
