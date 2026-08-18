require "test_helper"

class DemosControllerTest < ActionDispatch::IntegrationTest
  test "demo workspace is provisioned with a bounded number of database round trips" do
    queries = []
    subscriber = lambda do |_name, _started, _finished, _id, payload|
      queries << payload[:sql] unless payload[:cached] || payload[:name] == "SCHEMA"
    end

    ActiveSupport::Notifications.subscribed(subscriber, "sql.active_record") do
      get demo_dashboard_url
    end

    assert_operator queries.count, :<=, 17
    assert_operator queries.grep(/INSERT INTO/).count, :<=, 10
  end

  test "demo creates an isolated temporary account and opens the real dashboard" do
    assert_difference("User.where(demo_account: true).count", 3) do
      assert_difference("Project.count", 6) do
        get demo_dashboard_url
      end
    end

    demo_user = User.where(demo_account: true, full_name: "Demo Builder").order(:created_at).last
    assert_redirected_to dashboard_url
    assert demo_user.demo_expires_at.future?
    assert_in_delta 1.hour.from_now, demo_user.demo_expires_at, 10.seconds
    assert_equal 4, demo_user.projects.count
    assert_equal 2, demo_user.shared_projects.count
    assert_equal 3, demo_user.projects.reject(&:complete?).count
    assert_equal 1, demo_user.projects.count(&:complete?)
    assert_equal 5, demo_user.notifications.count
    assert_equal 5, demo_user.notifications.unread.count
    assert demo_user.notifications.where.not(project_activity_id: nil).exists?

    follow_redirect!
    assert_response :success
    assert_select "button.theme-toggle[data-action='theme#toggle']", count: 1
    assert_select "body[data-theme-storage-key='demo-workspace-theme']", count: 1
    assert_includes response.body, 'localStorage.setItem(themeStorageKey, "light")'
    assert_select "aside.demo-countdown-banner[data-controller='demo-countdown'].bg-lime-200.text-stone-950", count: 1
    assert_select "h1", "Projects"
    assert_select "article", count: 6
    assert_select "a[href='#{notifications_path}']", text: /Notifications\d+/
    assert_select "a.dashboard-new-project-action[href='#{new_project_path}']", text: /New project/
    assert_select "[data-demo-countdown-target='time'][role='timer']", text: /\A\d+:\d{2}\z/
    assert_select "form[action='#{start_project_demo_path}'][method='post'] button", text: "Ready to start a real project? Start a project →"
    assert_select "body", text: /Your demo expires in 10 minutes/, count: 0
    assert_select "body", text: /Expires in about 1 hour/, count: 0
  end

  test "starting a real project exits the demo before opening sign up" do
    get demo_dashboard_url
    follow_redirect!

    post start_project_demo_url

    assert_redirected_to new_user_registration_url
    follow_redirect!
    assert_response :success
    assert_select "body", text: /You are already signed in/, count: 0
    assert_select "form[action='#{user_registration_path}']"
  end

  test "demo includes a client-side shared project with commenting access" do
    get demo_dashboard_url
    demo_user = User.where(demo_account: true, full_name: "Demo Builder").order(:created_at).last
    project = demo_user.shared_projects.client_project.find_by!(name: "Boutique brand launch")

    assert project.view_and_comment?
    assert project.membership_for(demo_user).commenter?

    get client_project_url(project.share_token)
    assert_response :success
    assert_select "body", text: /View and comment/
    assert_select "textarea[name='milestone_comment[body]']", minimum: 1
    assert_select "input[type='submit'][value='Post comment']", minimum: 1
  end

  test "demo project pages use the real UI while invitations and uploads are disabled" do
    get demo_dashboard_url
    follow_redirect!
    demo_user = User.where(demo_account: true, full_name: "Demo Builder").order(:created_at).last
    project = demo_user.projects.client_project.first

    get friendly_project_url(demo_user.username, project.slug)

    assert_response :success
    assert_select "section[aria-label='Milestone progress tracker']", count: 0
    assert_select "a", text: "View Project Tracker ↗"
    assert_select "body", text: /Uploads are disabled in the demo/
    assert_select "#project-resources", text: /Supported: JPEG, PNG, WebP, PDF, and CSV\. Up to 5 images and 10 documents, 10 MB each\./
    assert_select "body", text: /Invite your client/, count: 0
    assert_select "textarea[name='project_note[body]']"
  end

  test "every demo project has requirements and SignalNest includes its saved generated requirements" do
    get demo_dashboard_url
    demo_user = User.where(demo_account: true, full_name: "Demo Builder").order(:created_at).last

    demo_user.accessible_projects.find_each do |project|
      assert project.resources.any? { |resource| Project.supported_document?(resource) }
      assert project.resources.any?(&:image?)
    end

    launch_project = demo_user.projects.find_by!(name: "SignalNest")
    requirements = launch_project.resources.find { |resource| resource.filename.to_s == DemosController::SIGNALNEST_REQUIREMENTS_FILENAME }
    dashboard_image = launch_project.resources.find { |resource| resource.filename.to_s == "signalnest-dashboard.png" }
    assert requirements
    assert dashboard_image
    assert_equal Rails.root.join("db/demo", DemosController::SIGNALNEST_REQUIREMENTS_FILENAME).binread, requirements.download
    assert_equal "requirements", requirements.resource_type
    assert_equal Rails.root.join("db/demo/signalnest-dashboard.png").binread, dashboard_image.download
    assert_not launch_project.resources.any? { |resource| resource.filename.to_s == "Jira-export.csv" }
    assert_not launch_project.resources.any? { |resource| resource.filename.to_s == "project-preview.png" }
    assert_equal DemosController::SIGNALNEST_NOTE, launch_project.project_notes.sole.body
    assert_includes launch_project.project_notes.sole.body, "need bulk tagging eventually"
    assert_includes launch_project.project_notes.sole.body, "maybe dark mode later not important"
    assert_empty launch_project.milestones
    assert_equal [
      "created a project note",
      "uploaded requirements “signalnest-requirements.md”",
      "created the project “SignalNest”"
    ], launch_project.project_activities.first(3).map(&:sentence)

    get friendly_project_url(demo_user.username, launch_project.slug)
    assert_response :success
    assert_select "[data-testid='project-images']", count: 0
    assert_select "[data-testid='milestone-source-documents']", text: /signalnest-dashboard\.png/
    assert_select "[data-testid='requirements-resource-badge']", text: "Requirements", count: 1
    assert_select "body", text: /Build your first milestones with AI/, count: 0

    get new_project_project_plan_url(launch_project)
    assert_response :success
    assert_select "input[name='requirements_document_ids[]'][type='checkbox']", count: 2
    assert_select "body", text: /signalnest-requirements\.md/
    assert_select "body", text: /Jira-export\.csv/, count: 0
    assert_select "body", text: /signalnest-dashboard\.png/

    project = demo_user.projects.client_project.first
    assert_not project.resources.any? { |resource| resource.content_type == "video/mp4" }
    get client_project_url(project.share_token)
    assert_response :success
    assert_select "#tracker-media-heading", count: 0
    assert_select "body", text: /Project media/, count: 0
    assert_select "img[alt='project-preview.png']", count: 0
    assert_select "video[controls]", count: 0
  end

  test "opening an existing SignalNest demo repairs its seeded resources" do
    get demo_dashboard_url
    demo_user = User.where(demo_account: true, full_name: "Demo Builder").order(:created_at).last
    launch_project = demo_user.projects.find_by!(name: "SignalNest")
    launch_project.update_column(:name, "Launch my SaaS")
    launch_project.project_activities.find_by!(action: "created", subject: "project").update!(detail: "Launch my SaaS")
    launch_project.resources.find { |resource| resource.filename.to_s == "signalnest-dashboard.png" }.purge
    launch_project.resources.attach(
      io: StringIO.new("old preview"), filename: "project-preview.png", content_type: "image/png"
    )
    launch_project.resources.attach(
      io: StringIO.new("old jira export"), filename: "signalnest_jira_import.csv", content_type: "text/csv"
    )
    launch_project.resources.attach(
      io: StringIO.new("old requirements"), filename: "saas_app_requirements_test.pdf", content_type: "application/pdf"
    )
    requirements = launch_project.resources.find { |resource| resource.filename.to_s == DemosController::SIGNALNEST_REQUIREMENTS_FILENAME }
    requirements.update!(resource_type: "context")
    launch_project.project_notes.sole.update!(body: DemosController::DEFAULT_NOTE)
    launch_project.project_activities.where(action: "uploaded", subject: [ "PDF", "CSV" ]).or(
      launch_project.project_activities.where(action: "created", subject: "note")
    ).delete_all

    get friendly_project_url(demo_user.username, launch_project.slug)

    assert_response :success
    launch_project.reload
    assert_equal "SignalNest", launch_project.name
    assert_not launch_project.resources.any? { |resource| resource.filename.to_s == "Jira-export.csv" }
    assert launch_project.resources.any? { |resource| resource.filename.to_s == "signalnest-dashboard.png" }
    assert_not launch_project.resources.any? { |resource| resource.filename.to_s == "project-preview.png" }
    assert_not launch_project.resources.any? { |resource| resource.filename.to_s == "signalnest_jira_import.csv" }
    assert_not launch_project.resources.any? { |resource| resource.filename.to_s == "saas_app_requirements_test.pdf" }
    assert_equal DemosController::SIGNALNEST_NOTE, launch_project.project_notes.sole.body
    repaired_requirements = launch_project.resources.find { |resource| resource.filename.to_s == DemosController::SIGNALNEST_REQUIREMENTS_FILENAME }
    assert_equal "requirements", repaired_requirements.resource_type
    assert_equal [ "requirements" ], launch_project.project_activities.where(action: "uploaded").pluck(:subject)
    assert_equal "created a project note", launch_project.project_activities.find_by!(action: "created", subject: "note").sentence
    assert_select "body", text: /Jira-export\.csv/, count: 0
    assert_select "[data-testid='project-images']", count: 0
    assert_select "[data-testid='milestone-source-documents']", text: /signalnest-dashboard\.png/
    assert_select "body", text: /need to add resend invite option if someone never accepts/
    assert_select "body", text: /Demo B\..*created a project note.*uploaded requirements.*signalnest-requirements\.md.*created the project.*SignalNest/m
    assert_select "body", text: /project-preview\.png/, count: 0
  end

  test "logging out and reopening the demo resumes the same temporary workspace" do
    get demo_dashboard_url
    first_demo = User.where(demo_account: true, full_name: "Demo Builder").order(:created_at).last
    original_expiration = first_demo.demo_expires_at
    first_demo.notifications.delete_all
    sign_out first_demo

    assert_no_difference("User.where(demo_account: true).count") do
      assert_no_difference("Project.count") do
        get demo_dashboard_url
      end
    end

    assert_redirected_to dashboard_url
    follow_redirect!
    assert_response :success
    assert_select "h1", "Projects"
    assert_not_includes response.body, 'localStorage.setItem(themeStorageKey, "light")'
    assert_equal original_expiration, first_demo.reload.demo_expires_at
    assert_equal 4, first_demo.projects.count
    assert_equal 2, first_demo.shared_projects.count
    assert first_demo.notifications.exists?
  end

  test "an existing demo proposal marks its seeded documents as already used" do
    get demo_dashboard_url
    demo_user = User.where(demo_account: true, full_name: "Demo Builder").order(:created_at).last
    launch_project = demo_user.projects.find_by!(name: "SignalNest")
    source_ids = launch_project.persisted_resource_attachments
      .select { |attachment| Project.supported_document?(attachment) }
      .map(&:id)
    launch_project.ai_generations.create!(
      user: demo_user,
      feature: :milestone_proposal,
      status: :succeeded,
      generated_at: Time.current,
      applied_at: Time.current,
      source_note_ids: launch_project.project_notes.ids,
      source_document_ids: source_ids
    )

    get friendly_project_url(demo_user.username, launch_project.slug)

    assert_response :success
    assert_select "[data-testid='used-milestone-source']", text: /Already used to generate milestones/, count: 2
  end

  test "demo co-op shows creator and collaborator attribution on the workspace and tracker" do
    get demo_dashboard_url
    creator = User.where(demo_account: true, full_name: "Demo Builder").order(:created_at).last
    project = creator.projects.coop_project.first
    collaborator = project.project_memberships.collaborator.first.user

    assert_equal "Jordan Lee", collaborator.full_name
    assert_equal [ creator.id, collaborator.id ].sort, project.project_activities.where.not(trackable_type: nil).reorder(nil).distinct.pluck(:user_id).sort

    get friendly_project_url(creator.username, project.slug)
    assert_response :success
    assert_select "section[aria-labelledby='project-team-heading']", text: /Demo B\..*Creator.*Jordan L\..*Collaborator/m
    assert_select "body", text: /Demo B\..*Jordan L\./m
    assert_select "body", text: /This is an individual project/, count: 0

    get client_project_url(project.share_token)
    assert_response :success
    assert_select "body", text: /Project team: Demo B\. and Jordan L\./
    assert_select "section[aria-label='Milestone progress tracker']", text: /Demo B\. and Jordan L\. are moving/
    assert_select "[data-testid='work-attribution']", minimum: 1
  end

  test "demo workspace seeds notifications for both collaborators" do
    get demo_dashboard_url
    creator = User.where(demo_account: true, full_name: "Demo Builder").order(:created_at).last
    studio_owner = User.where(demo_account: true, full_name: "Maya Chen").order(:created_at).last
    coop_collaborator = User.where(demo_account: true, full_name: "Jordan Lee").order(:created_at).last

    assert_equal 5, creator.notifications.count
    assert_equal 5, studio_owner.notifications.count
    assert_equal 5, coop_collaborator.notifications.count
    assert creator.notifications.joins(:project_activity).where(project_activities: { user_id: studio_owner.id }).exists?
    assert studio_owner.notifications.joins(:project_activity).where(project_activities: { user_id: creator.id }).exists?
    assert coop_collaborator.notifications.joins(:project_activity).where(project_activities: { user_id: creator.id }).exists?
  end

  test "old custom demo routes return to the real demo entry" do
    get demo_url
    assert_redirected_to demo_dashboard_url

    get tracker_demo_url
    assert_redirected_to demo_dashboard_url
  end

  test "demo profile settings and account deletion are blocked" do
    get demo_dashboard_url
    demo_user = User.where(demo_account: true, full_name: "Demo Builder").order(:created_at).last

    get edit_user_registration_url
    assert_redirected_to dashboard_url

    assert_no_difference("User.count") do
      delete user_registration_url, params: { user: { delete_confirmation: "DELETE" } }
    end
    assert_equal demo_user, User.find(demo_user.id)
  end
end
