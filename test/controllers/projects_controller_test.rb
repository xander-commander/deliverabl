require "test_helper"

class ProjectsControllerTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    users(:one).github_installations.create!(installation_id: 10_001, account_id: 20_001, account_login: "one-github", account_type: "User", repository_selection: "all", permissions: { "administration" => "write", "contents" => "write" })
    users(:two).github_installations.create!(installation_id: 10_002, account_id: 20_002, account_login: "two-github", account_type: "User", repository_selection: "all", permissions: { "administration" => "write", "contents" => "write" })
  end

  test "GitHub connection is required before opening or submitting a new project" do
    user = users(:one)
    user.github_installations.find_each(&:mark_revoked!)
    sign_in user

    get new_project_url
    assert_redirected_to edit_user_registration_url(anchor: "github-connection")
    assert_equal "Connect GitHub before starting a new project. You only need to do this once.", flash[:alert]

    assert_no_difference("Project.count") do
      post projects_url, params: { project: { name: "Blocked project", role_type: "developer" } }
    end
    assert_redirected_to edit_user_registration_url(anchor: "github-connection")
  end

  test "creator can create a project" do
    sign_in users(:one)
    assert_difference("Project.count", 1) do
      post projects_url, params: { project: { name: "Mobile App", client_name: "Northstar", role_type: "developer", deadline: "2026-11-01", visibility: "public_link" } }
    end
    project = Project.order(:created_at).last
    assert project.private_project?
    assert_redirected_to project_onboarding_url(project)
  end

  test "creator is told when a project name is already in use" do
    sign_in users(:one)

    assert_no_difference("Project.count") do
      post projects_url, params: { project: { name: "Website Refresh", role_type: "developer" } }
    end

    assert_response :unprocessable_content
    assert_select "body", text: /Name is already in use in your workspace/
  end

  test "creator sees project workspace" do
    project = projects(:public_website)
    project.project_activities.create!(user: users(:one), action: "updated", subject: "project settings", occurred_at: Time.current)
    sign_in users(:one)
    get project_url(project)
    assert_response :success
    assert_select "h1", "Website Refresh"
    assert_select "body[data-controller~='theme'][data-authenticated='true']"
    assert_select "button.theme-toggle[data-action='theme#toggle'][aria-label='Switch to dark mode']", count: 1
    assert_select "section[aria-label='Milestone progress tracker']", count: 0
    assert_select "h2", "Project setup"
    assert_select "body", text: /Project summary/
    assert_select "[data-testid='project-deadline']", text: /September 18, 2026.*(?:days away|Today|days ago)/m
    assert_select "body", text: /Delete project/, count: 0
    assert_select "input[name='project[resources][]'][type='file'][multiple]"
    assert_select "input[name='project[resources][]'][onchange*='requestSubmit']"
    assert_select "label[for='project_resources']", text: "Upload project resources"
    assert_select "details[data-testid='creator-milestone']", count: 2
    assert_select "details[data-testid='creator-milestone']", match: :first do
      assert_select "summary", text: /Milestone 1.*Project setup/m
    end
    assert_select "details[data-testid='creator-milestone'][open]", count: 0
    assert_select "[data-item-id]", count: 2
    assert_select "[data-controller~='milestone-item-disclosure'][data-action*='click->milestone-item-disclosure#toggleFromRow']", count: 2
    assert_select "button[data-action='click->milestone-item-disclosure#toggle'][aria-expanded='false'][aria-controls]", count: 2
    assert_select "button [data-milestone-item-disclosure-target='text'].truncate", count: 2
    assert_select "button [data-milestone-item-disclosure-target='cue'][hidden]", text: "View details", count: 2
    assert_select "[data-milestone-item-disclosure-target='panel'][hidden]", count: 2
    assert_select ".milestone-item-expanded", count: 0
    assert_select "[data-item-id] [aria-label^='Reorder'] button[aria-label^='Move']", count: 4
    assert_select "form[data-turbo-frame='project-workspace'] textarea[name='project_note[body]']"
    assert_select "details[data-testid='project-notes-disclosure']:not([open])[aria-labelledby='project-notes-heading']", text: /Working notes.*Ideas, decisions, and next steps/m
    assert_select "#project-notes-heading span.font-sans.font-normal", text: "Ideas, decisions, and next steps", count: 1
    assert_select "details[data-testid='project-notes-disclosure'] [data-note-selection-target]", count: 0
    assert_select "details[data-testid='project-notes-disclosure'] [data-testid='milestone-source-documents']", count: 0
    assert_select "details[data-testid='milestone-planning-disclosure']", count: 0
    assert_select "[data-testid='project-images']", count: 0
    assert_select "input[name='source'][value='project']", count: 0
    assert_select "input[type='submit'][value='Generate one new milestone']", count: 0
    assert_select "a[href='#{new_project_project_plan_path(project)}']", count: 0
    assert_select "body", text: /Generate milestones whenever you need them/, count: 0
    assert_select "body", text: /Build your first milestones/, count: 0
    assert_select "[data-testid='project-workspace-columns']" do
      assert_select "> [data-testid='project-main-column'].min-w-0 > details[data-testid='project-notes-disclosure']", count: 1
      assert_select "> aside > #project-resources", count: 1
    end
    assert_select "[data-testid='creator-milestone'].min-w-0 .milestone-workspace-detail", count: 2
    assert_select "form[action='#{project_milestones_path(project)}'] label", text: /Due date \(optional\)/, count: 1 do
      assert_select "input[name='milestone[due_date]'][type='date']", count: 1
    end
    assert_select "[data-testid='project-main-column'] aside.hire-cta-subtle", text: /Optional build services/
    assert_select "[data-testid='project-main-column'] aside a[href='#{hire_path}']", text: /Explore build services/
    assert_select "[data-testid='project-activity-panel'][aria-labelledby='project-activity-heading']"
    assert_select "[data-testid='project-activity-scroll'].overflow-y-auto"
    assert_select "[data-testid='jira-import-card'] a[href='#{project_jira_import_path(project)}']", text: "Import Jira CSV →"
    assert_select "[data-testid='notion-import-card'] a[href='#{project_notion_import_path(project)}']", text: "Import Notion PDF or CSV →"
    assert_operator response.body.index("id=\"project-summary\""), :<, response.body.index("id=\"project-resources\"")
    assert_operator response.body.index("id=\"project-resources\""), :<, response.body.index("id=\"jira-import\"")
    assert_operator response.body.index("id=\"jira-import\""), :<, response.body.index("id=\"notion-import\"")
  end

  test "creator does not see milestone generation callout before creating a milestone" do
    project = users(:one).projects.create!(name: "No milestones yet")
    sign_in users(:one)

    get friendly_project_url(project.creator.username, project.slug)

    assert_response :success
    assert_select "form[action='#{project_milestone_proposal_path(project)}']", count: 0
    assert_select "input[type='submit'][value='Generate one new milestone']", count: 0
    assert_select "details[data-testid='project-notes-disclosure'][aria-labelledby='project-notes-heading']", text: /Working notes.*Ideas, decisions, and next steps/m
    assert_select "details[data-testid='milestone-planning-disclosure']", count: 0
    assert_select "h2", text: "Build your first milestones with AI", count: 0
    assert_select "[data-testid='requirements-ready-callout']", count: 0
  end

  test "an explicit milestone link opens only the requested milestone" do
    project = projects(:public_website)
    milestone = milestones(:setup)
    sign_in users(:one)

    get project_url(project, open_milestone: milestone.id)

    assert_response :success
    assert_select "details[data-testid='creator-milestone'][open]", count: 1
    assert_select "details#milestone-#{milestone.id}[open]", count: 1
  end

  test "empty project points to its uploaded requirements when generating milestones" do
    project = users(:one).projects.create!(name: "Requirements ready")
    project.resources.attach(
      io: File.open(Rails.root.join("test/fixtures/files/project-requirements.pdf")),
      filename: "project-requirements.pdf",
      content_type: Project::MATERIAL_PDF_TYPE
    )
    sign_in users(:one)

    get friendly_project_url(project.creator.username, project.slug)

    assert_response :success
    assert_select "[data-testid='requirements-ready-callout']", count: 0
    assert_select "body", text: /Build your first milestones with AI/, count: 0
  end

  test "project notes and documents show when they have already been used for milestone generation" do
    project = projects(:public_website)
    used_note = project.project_notes.create!(user: users(:one), body: "Used launch note")
    project.project_notes.create!(user: users(:one), body: "Unused launch note")
    project.resources.attach(
      io: StringIO.new("Task,Owner\nPrepare launch email,Marketing"),
      filename: "used-source.csv",
      content_type: "text/csv"
    )
    used_document = project.resources.attachments.last
    project.resources.attach(
      io: StringIO.new("Task,Owner\nReview launch metrics,Product"),
      filename: "unused-source.csv",
      content_type: "text/csv"
    )
    project.ai_generations.create!(
      user: users(:one),
      feature: :milestone_proposal,
      status: :succeeded,
      generated_at: Time.current,
      applied_at: Time.current,
      source_note_ids: [ used_note.id ],
      source_document_ids: [ used_document.id ]
    )
    sign_in users(:one)

    get project_url(project)

    assert_response :success
    assert_select "[data-testid='used-milestone-source']", text: /Already used to generate milestones/, count: 2
    assert_select "label", text: /used-source\.csv.*Already used to generate milestones/m, count: 1
    assert_select "label", text: /unused-source\.csv.*Already used to generate milestones/m, count: 0
    assert_select "[data-testid='milestone-source-notes'] label", text: /Used launch note.*Already used to generate milestones|Already used to generate milestones.*Used launch note/m, count: 1
    assert_select "[data-testid='milestone-source-notes'] label", text: /Unused launch note.*Already used to generate milestones|Already used to generate milestones.*Unused launch note/m, count: 0
    assert_select "[data-testid='saved-project-note'] [data-testid='used-milestone-source']", count: 0
  end

  test "project notes and documents are not marked as used when a generated proposal is abandoned" do
    project = projects(:public_website)
    note = project.project_notes.create!(user: users(:one), body: "Draft proposal note")
    project.resources.attach(
      io: StringIO.new("Task,Owner\nDraft launch email,Marketing"),
      filename: "draft-source.csv",
      content_type: "text/csv"
    )
    document = project.resources.attachments.last
    project.ai_generations.create!(
      user: users(:one),
      feature: :milestone_proposal,
      status: :succeeded,
      generated_at: Time.current,
      source_note_ids: [ note.id ],
      source_document_ids: [ document.id ]
    )
    sign_in users(:one)

    get project_url(project)

    assert_response :success
    assert_select "[data-testid='used-milestone-source']", count: 0
  end

  test "project only marks the sources included in the applied milestone generation" do
    user = users(:one)
    project = user.projects.create!(name: "Source selection")
    project.resources.attach(io: StringIO.new("Generated requirements"), filename: "requirements.md", content_type: "text/markdown")
    requirements = project.resources.attachments.last
    requirements.update!(resource_type: "requirements")
    project.resources.attach(io: StringIO.new("Task\nUnrelated work"), filename: "other-work.csv", content_type: "text/csv")
    other_resource = project.resources.attachments.last
    project.ai_generations.create!(
      user: user,
      feature: :milestone_proposal,
      status: :succeeded,
      generated_at: Time.current,
      applied_at: Time.current,
      source_document_ids: [ requirements.id ]
    )
    project.project_activities.create!(user: user, action: "applied", subject: "generated milestone proposal", occurred_at: Time.current)
    sign_in user

    get project_url(project)

    assert_response :success
    assert_select "label", text: /requirements\.md.*Already used to generate milestones/m, count: 1
    assert_select "label", text: /other-work\.csv.*Already used to generate milestones/m, count: 0
    assert_select "#proposal_document_#{other_resource.id}", count: 1
  end

  test "creator can publish a completed project tracker to their portfolio" do
    project = projects(:public_website)
    project.milestones.update_all(status: Milestone.statuses.fetch("completed"), completed_at: Time.current)
    project.milestones.each { |milestone| milestone.milestone_items.update_all(completed: true) }
    sign_in users(:one)

    get project_url(project)
    assert_select "section[aria-labelledby='portfolio-publishing-heading']", text: /Add it to your portfolio/

    patch project_url(project), params: { project: { show_on_portfolio: true } }

    assert_redirected_to friendly_project_url(project.creator.username, project.slug)
    assert project.reload.show_on_portfolio?
    get portfolio_url(project.creator.username)
    assert_select "section[aria-label='Milestone progress tracker']"
  end

  test "creator can save and see multiple project notes" do
    sign_in users(:one)
    project = projects(:public_website)

    assert_difference("ProjectNote.count", 2) do
      post project_project_notes_url(project), params: { project_note: { body: "Call the client after QA." } }
      post project_project_notes_url(project), params: { project_note: { body: "Confirm the launch checklist." } }
    end

    assert_redirected_to friendly_project_url(project.creator.username, project.slug, open_notes: 1)
    assert_equal [ "Confirm the launch checklist.", "Call the client after QA." ], project.project_notes.pluck(:body)
    assert_equal "note", project.project_activities.first.subject
    follow_redirect!
    assert_select "[data-testid='project-notes-disclosure'][open]", count: 1
    assert_select "[data-testid='saved-project-note']", count: 2
    assert_select "[data-testid='saved-project-notes']", text: /Call the client after QA\..*Confirm the launch checklist\.|Confirm the launch checklist\..*Call the client after QA\./m
    assert_select "[data-testid='saved-project-note-details']", count: 2
    assert_select "[data-testid='saved-project-note-details']:not([open])", count: 2
    assert_select "[data-testid='saved-project-note-details'].group\\/note summary .line-clamp-2", count: 2
    assert_select "[data-testid='saved-project-note-details'] summary .group-open\\/note\\:hidden", count: 4
    assert_select "[data-testid='saved-project-note-details'] summary", text: /Show full note/, count: 2
    assert_select "[data-testid='saved-project-note-details'][data-controller='note-disclosure']", count: 2
    assert_select "[data-note-disclosure-target='preview']", count: 2
    assert_select "[data-note-disclosure-target='show']", count: 2
    assert_select "[data-note-disclosure-target='hide']", count: 2
    assert_select "[data-testid='saved-project-note'] dialog", count: 2
    assert_select "[data-testid='saved-project-note'] [data-action='dialog#open']", text: "Delete", count: 2
    assert_select "[data-testid='saved-project-note'] [data-turbo-confirm]", count: 0
    assert_select "details[data-controller~='note-selection']" do
      assert_select "p.text-base.leading-6", text: /Select project notes, PDF requirements, CSV work, or screenshots/
      assert_select "[data-testid='milestone-source-notes'] input[name='note_ids[]'][type='checkbox'][form='milestone-proposal-form']", count: 2
      assert_select "input[data-note-selection-target='all'][type='checkbox']", count: 1
      assert_select "input.milestone-source-submit[data-note-selection-target='button'][disabled][value='Select notes to create milestones']", count: 1
      assert_select "form#milestone-proposal-form[data-controller='generation-form']" do
        assert_select "[data-generation-form-target='overlay'][hidden]", text: /Turning sources into milestones/
      end
    end
    assert_operator response.body.index("project_note_body"), :<, response.body.index("saved-project-notes")
  end

  test "creator can delete a saved project note" do
    sign_in users(:one)
    project = projects(:public_website)
    note = project.project_notes.create!(user: users(:one), body: "No longer needed")

    assert_difference("ProjectNote.count", -1) do
      delete project_project_note_url(project, note)
    end

    assert_redirected_to friendly_project_url(project.creator.username, project.slug, open_notes: 1)
    follow_redirect!
    assert_select "[data-testid='project-notes-disclosure'][open]", count: 1
  end

  test "friendly project url resolves through username and project slug" do
    sign_in users(:one)
    project = projects(:public_website)

    get friendly_project_url(users(:one).username, project.slug)

    assert_response :success
    assert_select "h1", project.name
  end

  test "creator can upload a project resource" do
    sign_in users(:one)
    project = projects(:public_website)
    resource = Rack::Test::UploadedFile.new(Rails.root.join("public/icon.png"), "image/png")

    patch project_url(project), params: { project: { resources: [ resource ] } }

    assert_redirected_to friendly_project_url(project.creator.username, project.slug)
    assert project.reload.resources.attached?
    patch project_url(project), params: { project: { resources: [ Rack::Test::UploadedFile.new(Rails.root.join("public/icon.png"), "image/png") ] } }
    assert_equal 2, project.reload.resources.count
    attachment = project.resources.attachments.first
    get project_url(project)
    assert_select "a[href='#{project_project_resource_path(project, attachment)}'][target='_blank']", text: /View/
    assert_select "button[aria-label='Delete icon.png']"
    assert_select "[data-testid='project-resource'][data-controller='dialog']", count: 2 do
      assert_select "dialog[data-dialog-target='dialog'][data-action='click->dialog#closeOnBackdrop']", count: 2
      assert_select "button[data-action='dialog#close']", text: "Keep file", count: 2
      assert_select "form[action^='/projects/'][method='post'] button[aria-label='Confirm delete icon.png']", text: "Delete resource", count: 2
    end
    assert_select "[data-testid='project-resource'] [data-turbo-confirm]", count: 0
    assert_select "[data-testid='project-resource'] [title='icon.png'].break-words", text: "icon.png"
    assert_select "[data-testid='project-resource'] a", text: "View file ↗"
    assert_select "[data-testid='project-images']", count: 0
    assert_select "[data-testid='milestone-source-documents']", text: /icon\.png/
  end

  test "project materials reject Word documents with conversion guidance" do
    sign_in users(:one)
    project = projects(:public_website)
    docx = Rack::Test::UploadedFile.new(Rails.root.join("test/fixtures/files/project-resource.txt"), "application/vnd.openxmlformats-officedocument.wordprocessingml.document", false, original_filename: "brief.docx")

    assert_no_difference("project.resources.count") do
      patch project_url(project), params: { project: { resources: [ docx ] } }
    end

    assert_response :unprocessable_content
    assert_select "[role='alert']", text: /Convert your Word document to PDF, then try again/
  end

  test "creator can save a project link visible on their project page" do
    sign_in users(:one)
    project = projects(:public_website)

    patch project_url(project), params: { project: { resource_url: "https://example.com/prototype" } }

    assert_redirected_to friendly_project_url(project.creator.username, project.slug)
    assert_equal "https://example.com/prototype", project.reload.resource_url
    get project_url(project)
    assert_select "a[href='https://example.com/prototype'][target='_blank']", text: /Project link.*Open/m
  end

  test "an invited user can create projects from the same account" do
    sign_in users(:two)
    get new_project_url
    assert_response :success

    assert_difference("users(:two).projects.count", 1) do
      post projects_url, params: { project: { name: "My Own Project", role_type: "developer" } }
    end
  end

  test "project deletion requires typed confirmation" do
    sign_in users(:one)
    project = projects(:public_website)

    assert_no_difference("Project.count") do
      delete project_url(project), params: { delete_confirmation: "delete" }
    end
    assert_response :unprocessable_content
    assert_select "input[name='delete_confirmation']"
    assert_select "body", text: /Type DELETE in uppercase/

    assert_difference("Project.count", -1) do
      delete project_url(project), params: { delete_confirmation: "DELETE" }
    end
    assert_redirected_to dashboard_url
  end

  test "project deletion controls only appear in project settings" do
    sign_in users(:one)
    project = projects(:public_website)

    get project_url(project)
    assert_select "input[aria-label='Type DELETE to confirm project deletion']", count: 0

    get edit_project_url(project)
    assert_response :success
    assert_select "details[data-testid='delete-all-milestones']", text: /Delete all milestones.*2 milestones.*project will remain/m
    assert_select "form[action='#{destroy_all_project_milestones_path(project)}'] input[aria-label='Type DELETE to confirm deletion of all milestones']"
    assert_select "details", text: /Delete project/
    assert_select "input[aria-label='Type DELETE to confirm project deletion']"
  end

  test "project tracker shows a live demo link" do
    sign_in users(:one)
    project = projects(:public_website)
    project.update!(demo_url: "https://demo.example.com")

    get project_url(project)

    assert_response :success
    assert_select "a[href='https://demo.example.com'][target='_blank']", text: /View live demo/
  end

  test "creator workspace renders project and demo links together" do
    sign_in users(:one)
    project = projects(:public_website)
    project.update!(resource_url: "https://example.com/project", demo_url: "https://demo.example.com")

    get friendly_project_url(project.creator.username, project.slug)

    assert_response :success
    assert_select "a[href='https://example.com/project'][target='_blank']", text: /Project link.*Open/m
    assert_select "a[href='https://demo.example.com'][target='_blank']", text: /View live demo.*Open/m
  end

  test "creator can create a private personal project without client details" do
    sign_in users(:one)
    assert_difference("Project.count", 1) do
      post projects_url, params: { project: { name: "Deliverabl", role_type: "developer", deadline: "2026-11-01" } }
    end

    project = Project.order(:created_at).last
    assert project.private_project?
    assert_equal "My project", project.client_name
    follow_redirect!
    assert_select "[data-testid='project-onboarding'][data-step='requirements']"
    post finish_project_onboarding_url(project)
    follow_redirect!
    assert_select "section.private-workspace-callout", text: /Private workspace/
  end
end
