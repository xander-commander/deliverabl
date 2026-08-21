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
      post projects_url, params: { project: { name: "Blocked project", project_kind: "personal_project", role_type: "developer" } }
    end
    assert_redirected_to edit_user_registration_url(anchor: "github-connection")
  end

  test "creator can create a project" do
    sign_in users(:one)
    assert_difference("Project.count", 1) do
      post projects_url, params: { project: { name: "Mobile App", client_name: "Northstar", source_type: "organic", role_type: "developer", deadline: "2026-11-01", visibility: "public_link" } }
    end
    project = Project.order(:created_at).last
    assert project.private_project?
    assert_redirected_to project_onboarding_url(project)
  end

  test "creator is told when a project name is already in use" do
    sign_in users(:one)

    assert_no_difference("Project.count") do
      post projects_url, params: { project: { name: "Website Refresh", project_kind: "personal_project", role_type: "developer" } }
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
    assert_select "a[href='#{client_project_path(project.share_token)}']", "View Project Tracker ↗"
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
    project = users(:one).projects.create!(name: "No milestones yet", project_kind: :personal_project)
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
    project = users(:one).projects.create!(name: "Requirements ready", project_kind: :personal_project)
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
    project = user.projects.create!(name: "Source selection", project_kind: :personal_project)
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

  test "co-op project choice has its own green icon" do
    sign_in users(:one)
    get new_project_url

    assert_response :success
    assert_select "a[href='#{new_project_path(project_kind: :coop_project)}'] span.bg-lime-200", text: "⇄"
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

  test "individual project type link opens the full highlighted edit page" do
    sign_in users(:one)
    project = users(:one).projects.create!(name: "Personal SaaS", project_kind: :personal_project)

    get project_url(project)

    destination = edit_project_path(project, highlight: "project_type", anchor: "change-project-type")
    assert_select "a[href='#{destination}'][data-turbo-frame='_top']", text: "Change project type"

    get destination
    assert_response :success
    assert_select "#change-project-type.border-orange-500"
  end

  test "creator can upload a project resource that the client can view" do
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

    sign_out users(:one)
    sign_in users(:two)
    get client_project_url(project.share_token)
    assert_response :success
    assert_select "h2", text: "Project resources"
    assert_select "a[href='#{project_project_resource_path(project, attachment)}'][target='_blank']", text: /icon\.png.*View/m
    get project_project_resource_url(project, attachment)
    assert_response :success
    assert_select "a[href='#{client_project_path(project.share_token)}']", text: "Back to tracker"
    assert_select "a", text: "Back to project", count: 0
    assert_select "img"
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

  test "creator can save a project link visible on the tracker" do
    sign_in users(:one)
    project = projects(:public_website)

    patch project_url(project), params: { project: { resource_url: "https://example.com/prototype" } }

    assert_redirected_to friendly_project_url(project.creator.username, project.slug)
    assert_equal "https://example.com/prototype", project.reload.resource_url
    get client_project_url(project.share_token)
    assert_select "a[href='https://example.com/prototype'][target='_blank']", text: /Project link.*Open/m
  end

  test "an invited user can create projects from the same account" do
    sign_in users(:two)
    get new_project_url
    assert_response :success

    assert_difference("users(:two).projects.count", 1) do
      post projects_url, params: { project: { name: "My Own Project", project_kind: "personal_project", role_type: "developer" } }
    end
  end

  test "client project requires the invited account" do
    project = projects(:public_website)
    get client_project_url(project.share_token)
    assert_response :unauthorized
    assert_select "body", text: /private project/i

    sign_in users(:two)
    get client_project_url(project.share_token)
    assert_response :success
    assert project.reload.client_last_viewed_at.present?
    assert_select "h1", "Website Refresh"
    assert_select "button.theme-toggle[data-action='theme#toggle']", count: 1
    assert_select "body", text: /View only/
    assert_select "a[href='#{dashboard_path}']", text: /Back to dashboard/
    assert_select "section[aria-labelledby='email-updates-heading']", text: /Daily activity recap.*Once a day/m
    assert_select "body", text: /Project target deadline/
    assert_select "body", text: /Optional build services|Want us to build it\?|Explore build services/, count: 0
    assert_select "a[href='#{hire_path}']", text: "Hire us →", count: 0
    assert_select "section[aria-label='Milestone progress tracker']"
    assert_select "section[aria-label='Milestone progress tracker']", count: 1
    assert_select "section[data-testid='tracker-progress-overview'][aria-labelledby='tracker-progress-heading']", count: 1 do
      assert_select "[role='progressbar'][aria-label='Project completion'][aria-valuemin='0'][aria-valuemax='100'][aria-valuenow='#{project.progress_percentage}']", count: 1
      assert_select "[data-testid='tracker-progress-stage']", count: project.milestones.count
      assert_select "[data-testid='tracker-progress-stage']", text: /Milestone 1.*Completed/m, count: 1
      assert_select "[data-testid='tracker-progress-stage']", text: /Milestone 2.*Current/m, count: 1
    end
    assert_select "[role='tablist'][aria-label='Select a milestone']"
    assert_select "button [data-milestone-tracker-target='cue']", text: /View details/, minimum: 1
    assert_select "button.client-tracker-current[aria-selected='false'] [data-milestone-tracker-target='cue']", text: /Start here.*View details/, count: 1
    assert_select "body", text: /Select a milestone to view its deliverables, evidence, progress, and next step/
    assert_select "section[aria-label='Milestone progress tracker']", text: /Project target.*September 18, 2026/m
    assert_select "body", text: /Milestone 1/
    assert_select "body", text: /Completed on/
    assert_select ".milestone-detail-panel li p.text-base.leading-6", minimum: 1
    assert_select ".tracker-status-badge", minimum: 1
    assert_select ".tracker-detail-count", minimum: 1
  end

  test "repeated tracker views do not write the last-viewed timestamp on every request" do
    project = projects(:public_website)
    sign_in users(:two)

    get client_project_url(project.share_token)
    first_viewed_at = project.reload.client_last_viewed_at

    travel 1.minute do
      get client_project_url(project.share_token)
    end

    assert_equal first_viewed_at, project.reload.client_last_viewed_at
  end

  test "tracker uses a colored vertical milestone rail for five or more milestones" do
    project = projects(:public_website)
    3.times do |index|
      project.milestones.create!(name: "Later milestone #{index + 3}", status: :upcoming, position: index + 3)
    end
    sign_in users(:two)

    get client_project_url(project.share_token)

    assert_response :success
    assert_select "[data-testid='milestone-tracker-layout'][data-milestone-layout='vertical']"
    assert_select "[role='tablist'][aria-orientation='vertical']" do
      assert_select "button.milestone-color-tab.w-full.scroll-mt-2", count: 5
      assert_select "button[data-orientation='vertical']", count: 5
      assert_select "button[aria-selected='true']", count: 0
    end
    assert_select "[data-milestone-tracker-target='panel'][hidden]", count: 5
    milestone_styles = css_select("button.milestone-color-tab").map { |button| button["style"] }
    assert_equal 5, milestone_styles.uniq.length

    selected_milestone = project.milestones.order(:position, :created_at).last
    get client_project_url(project.share_token, selected_milestone: selected_milestone.id)
    assert_select "button[aria-controls='milestone-details-#{selected_milestone.id}'][aria-selected='true']", count: 1
    assert_select "#milestone-details-#{selected_milestone.id}:not([hidden])", count: 1
  end

  test "only an authorized signed-in user can subscribe to project updates" do
    project = projects(:public_website)
    sign_in users(:two)

    assert_difference("ProjectSubscription.count", 1) do
      post client_project_subscriptions_url(project.share_token), params: { email: "someone-else@example.com" }
    end

    assert_redirected_to client_project_url(project.share_token)
    assert_equal users(:two).email, project.project_subscriptions.last.email
  end

  test "project changes are collected without sending an immediate email" do
    sign_in users(:one)
    project = projects(:public_website)
    project.project_subscriptions.create!(email: "subscriber@example.com")

    assert_no_enqueued_emails do
      patch project_url(project), params: { project: { deadline: "2026-12-01" } }
    end
    assert_equal "updated", project.project_activities.order(:created_at).last.action
  end

  test "private project requires the matching client account" do
    get client_project_url(projects(:private_app).share_token)
    assert_response :unauthorized
    assert_select "h1", "Secret App"
    sign_in users(:two)
    get client_project_url(projects(:private_app).share_token)
    assert_response :success
    assert_select "a[href='#{dashboard_path}']", text: /Back to dashboard/
  end

  test "creator can send a private invitation" do
    sign_in users(:one)
    assert_enqueued_emails 1 do
      post send_to_client_project_url(projects(:public_website)), params: { client_email: "new-client@example.com" }
    end
    project = projects(:public_website)
    assert_redirected_to friendly_project_url(project.creator.username, project.slug)
    assert projects(:public_website).reload.private_project?
    assert_equal "new-client@example.com", projects(:public_website).client_email
    get project_url(projects(:public_website))
    assert_select "body", text: /new-client@example\.com.*Invitation pending.*Revoke access/m
  end

  test "creator can choose the client access level" do
    sign_in users(:one)
    project = projects(:public_website)
    assert project.view_only?

    patch project_url(project), params: { project: { client_access: "view_and_comment" } }

    assert_redirected_to friendly_project_url(project.creator.username, project.slug)
    assert project.reload.view_and_comment?
    follow_redirect!
    assert_select "section[aria-labelledby='client-access-heading']"
    assert_select "section[aria-label='Milestone progress tracker']", count: 0

    get client_project_url(project.share_token)
    assert_select "form[action='#{project_milestone_milestone_comments_path(project, milestones(:setup))}']"

    sign_out users(:one)
    sign_in users(:two)
    get client_project_url(project.share_token)
    assert_select "body", text: /View and comment/
    assert_select "form[action='#{project_milestone_milestone_comments_path(project, milestones(:setup))}']"
  end

  test "new projects default to view only" do
    sign_in users(:one)

    post projects_url, params: { project: { name: "Collaborative project", client_name: "Example Client", project_kind: "client_project", role_type: "developer" } }

    assert Project.order(:created_at).last.view_only?
  end

  test "comments stay hidden until a client has been invited" do
    sign_in users(:one)
    project = users(:one).projects.create!(name: "Unshared work", project_kind: :client_project, client_name: "Client", client_access: :view_and_comment)
    project.milestones.create!(name: "First milestone", status: :current)

    get project_url(project)

    assert_select "section[id^='milestone-comments-']", count: 0
  end

  test "personal project tracker does not offer email updates to its creator" do
    sign_in users(:one)
    project = users(:one).projects.create!(name: "Private work", project_kind: :personal_project)

    get client_project_url(project.share_token)

    assert_response :success
    assert_select "#email-updates-heading", count: 0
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

  test "creator preview has a back button" do
    sign_in users(:one)
    project = projects(:public_website)
    get client_project_url(project.share_token)

    assert_response :success
    assert_select "a[href='#{friendly_project_path(project.creator.username, project.slug)}']", text: /Back to project/
    assert_select "[data-testid='tracker-header-brand'][class*='sm:absolute'][class*='sm:left-1/2'][class*='sm:-translate-x-1/2']", count: 1
  end

  test "invited visitor creates a full account that can also own projects" do
    project = projects(:private_app)
    project.update!(client_email: "invited@example.com")

    assert_difference("User.member.count", 1) do
      post client_project_signup_url(project.share_token), params: {
        user: {
          full_name: "Invited User",
          username: "invited_user",
          time_zone: "Central Time (US & Canada)",
          email: "invited@example.com",
          password: "password",
          password_confirmation: "password"
        }
      }
    end

    assert_redirected_to client_project_url(project.share_token)
    member = User.find_by!(email: "invited@example.com")
    assert member.member?
    assert_equal "Invited User", member.full_name

    # A brand-new account must clear the mandatory post-signup terms review
    # before reaching anything else — see ApplicationController#require_terms_review!.
    TermsAcceptance.record!(user: member, kind: "terms_and_privacy")
    TermsAcceptance.record!(user: member, kind: "acceptable_use_policy")

    get new_project_url
    assert_redirected_to edit_user_registration_url(anchor: "github-connection")
  end

  test "creator chooses a project type before seeing the form" do
    sign_in users(:one)
    get new_project_url
    assert_response :success
    assert_select "a[href='#{dashboard_path}']", text: "← Dashboard"
    assert_select "h2", text: "Personal project"
    assert_select "h2", text: "Co-op project"
    assert_select "h2", text: "Client project"
    assert_select "h2", text: "Take-home project", count: 0
    assert_select "h2", text: "Class project", count: 0
    assert_select "h2", text: "Job + project assessment", count: 0
    assert_operator response.body.index("Personal project"), :<, response.body.index("Co-op project")
    assert_operator response.body.index("Co-op project"), :<, response.body.index("Client project")

    get new_project_url(project_kind: "personal_project")
    assert_response :success
    assert_select "input[name='project[project_kind]'][value='personal_project']"
    assert_select "input[name='project[client_name]']", count: 0

    get new_project_url(project_kind: "education_project")
    assert_response :success
    assert_select "input[name='project[project_kind]'][value='education_project']", count: 0

    get new_project_url(project_kind: "take_home_project")
    assert_select "input[name='project[project_kind]'][value='take_home_project']"
    assert_select "input[placeholder='Servant']", count: 0
  end

  test "project tracker shows a live demo link" do
    sign_in users(:one)
    project = projects(:public_website)
    project.update!(demo_url: "https://demo.example.com")

    get client_project_url(project.share_token)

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

  test "individual can post a job without a company name" do
    sign_in users(:one)

    assert_difference("Project.job_posting.count", 1) do
      post projects_url, params: { project: { name: "Product designer", project_kind: "job_posting", opportunity_poster: "individual_poster", role_type: "designer" } }
    end

    project = Project.order(:created_at).last
    assert project.individual_poster?
    assert_nil project.company_name
    assert_equal users(:one).display_name, project.context_name
  end

  test "applicant joins a job assessment with cloned milestones" do
    job = users(:one).projects.create!(name: "Software Engineer", company_name: "Servant", project_kind: :job_posting, participant_limit: 1, enrollment_deadline: 1.week.from_now)
    milestone = job.milestones.create!(name: "Build prototype", status: :current)
    milestone.milestone_items.create!(name: "Ship the core flow")
    sign_in users(:two)

    assert_difference([ "ProjectApplication.count", "users(:two).projects.count" ], 1) do
      post project_applications_url(job.share_token)
    end

    application = job.project_applications.last
    assert_redirected_to friendly_project_url(users(:two).username, application.participant_project.slug)
    assert_equal [ "Build prototype" ], application.participant_project.milestones.pluck(:name)
    assert application.participant_project.collaborator?(users(:one))
    assert_not job.reload.accepting_participants?

    follow_redirect!
    assert_select "body", text: /Need help finishing this project\?/, count: 0

    sign_out users(:two)
    sign_in users(:one)
    get project_url(job)
    assert_response :success
    assert_select "body", text: /Need help finishing this project\?/, count: 0
  end

  test "creator can create a private personal project without client details" do
    sign_in users(:one)
    assert_difference("Project.personal_project.count", 1) do
      post projects_url, params: { project: { name: "Deliverabl", project_kind: "personal_project", role_type: "developer", deadline: "2026-11-01" } }
    end

    project = Project.order(:created_at).last
    assert project.private_project?
    assert_equal "My project", project.client_name
    follow_redirect!
    assert_select "[data-testid='project-onboarding'][data-step='requirements']"
    post finish_project_onboarding_url(project)
    follow_redirect!
    assert_select "section.private-workspace-callout", text: /Private workspace/
    assert_select "a", text: /View as client/, count: 0

    get client_project_url(project.share_token)
    assert_response :success
    sign_out users(:one)
    get client_project_url(project.share_token)
    assert_redirected_to new_user_session_url
  end
end
