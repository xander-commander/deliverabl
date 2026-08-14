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
    assert_select "h1", "Projects"
    assert_select "article", count: 6
    assert_select "a[href='#{notifications_path}']", text: /Notifications\d+/
    assert_select "a[href='#{new_project_path}']", text: /New project/
    assert_select "[data-demo-countdown-target='time'][role='timer']", text: /\A\d+:\d{2}\z/
    assert_select "body", text: /Expires in about 1 hour/, count: 0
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
    assert_select "body", text: /Invite your client/, count: 0
    assert_select "textarea[name='project_note[body]']"
  end

  test "every demo project has requirements and tracker does not show project pictures" do
    get demo_dashboard_url
    demo_user = User.where(demo_account: true, full_name: "Demo Builder").order(:created_at).last

    demo_user.accessible_projects.find_each do |project|
      assert project.resources.any? { |resource| resource.content_type == Project::MATERIAL_PDF_TYPE }
      assert project.resources.any?(&:image?)
    end

    launch_project = demo_user.projects.find_by!(name: "Launch my SaaS")
    requirements = launch_project.resources.find { |resource| resource.filename.to_s == "saas_app_requirements_test.pdf" }
    assert requirements
    assert_equal Rails.root.join("db/demo/saas_app_requirements_test.pdf").binread, requirements.download
    assert_empty launch_project.milestones

    get friendly_project_url(demo_user.username, launch_project.slug)
    assert_response :success
    assert_select "[data-testid='requirements-ready-callout']", text: /Your requirements are ready.*saas_app_requirements_test\.pdf/m
    assert_select "a[href='#{new_project_project_plan_path(launch_project)}']", text: "Generate milestones from requirements →"

    get new_project_project_plan_url(launch_project)
    assert_response :success
    assert_select "input[name='requirements_document_id'][checked]", count: 1
    assert_select "body", text: /saas_app_requirements_test\.pdf/

    project = demo_user.projects.client_project.first
    assert_not project.resources.any? { |resource| resource.content_type == "video/mp4" }
    get client_project_url(project.share_token)
    assert_response :success
    assert_select "#tracker-media-heading", count: 0
    assert_select "body", text: /Project media/, count: 0
    assert_select "img[alt='project-preview.png']", count: 0
    assert_select "video[controls]", count: 0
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
    assert_equal original_expiration, first_demo.reload.demo_expires_at
    assert_equal 4, first_demo.projects.count
    assert_equal 2, first_demo.shared_projects.count
    assert first_demo.notifications.exists?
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
