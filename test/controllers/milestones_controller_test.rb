require "test_helper"

class MilestonesControllerTest < ActionDispatch::IntegrationTest
  test "creator can delete all milestones without deleting the project" do
    sign_in users(:one)
    project = projects(:public_website)
    milestone_count = project.milestones.count
    item_count = project.milestones.joins(:milestone_items).count

    assert_no_difference([ "Milestone.count", "MilestoneItem.count" ]) do
      delete destroy_all_project_milestones_url(project), params: { delete_confirmation: "delete" }
    end
    assert_redirected_to edit_project_url(project)

    assert_difference("Milestone.count", -milestone_count) do
      assert_difference("MilestoneItem.count", -item_count) do
        assert_no_difference("Project.count") do
          delete destroy_all_project_milestones_url(project), params: { delete_confirmation: "DELETE" }
        end
      end
    end

    assert_redirected_to edit_project_url(project)
    assert_empty project.milestones.reload
    assert_equal "deleted all #{milestone_count} milestones", project.project_activities.first.sentence
  end

  test "collaborator cannot delete all milestones" do
    project = projects(:public_website)
    project.project_memberships.find_by!(user: users(:two)).update!(role: :collaborator)
    sign_in users(:two)

    assert_no_difference("Milestone.count") do
      delete destroy_all_project_milestones_url(project), params: { delete_confirmation: "DELETE" }
    end

    assert_redirected_to friendly_project_url(project.creator.username, project.slug)
  end

  test "creator can add and update milestone work" do
    sign_in users(:one)
    project = projects(:public_website)
    assert_difference("Milestone.count", 1) do
      post project_milestones_url(project), params: { milestone: { name: "Launch" } }
    end
    milestone = project.milestones.order(:created_at).last
    assert_difference("MilestoneItem.count", 1) do
      post project_milestone_milestone_items_url(project, milestone), params: { milestone_item: { name: "Deploy production" } }
    end
    patch project_milestone_url(project, milestone), params: { milestone: { name: "Production launch", status: "current" } }
    assert_redirected_to friendly_project_url(project.creator.username, project.slug, open_milestone: milestone.id, anchor: "milestone-#{milestone.id}")
    assert milestone.reload.current?
    assert_equal "Production launch", milestone.name
    assert_equal milestone, project.project_activities.find_by(trackable: milestone).trackable
  end

  test "video links are added only after a milestone is created" do
    sign_in users(:one)
    project = projects(:public_website)

    get friendly_project_url(project.creator.username, project.slug)

    assert_select "form[action='#{project_milestones_path(project)}'] input[name='milestone[video_url]']", count: 0
    assert_select "form[action='#{project_milestone_path(project, milestones(:authentication))}'] input[name='milestone[video_url]']", count: 1

    post project_milestones_url(project), params: {
      milestone: { name: "Video later", video_url: "https://example.com/too-early" }
    }
    milestone = project.milestones.find_by!(name: "Video later")
    assert_nil milestone.video_url

    patch project_milestone_url(project, milestone), params: {
      milestone: { video_url: "https://example.com/walkthrough" }
    }
    assert_equal "https://example.com/walkthrough", milestone.reload.video_url
  end

  test "co-op collaborator actions are attributed beside milestones and deliverables" do
    project = users(:one).projects.create!(name: "Shared launch", client_name: "Launch team", project_kind: :coop_project)
    project.project_memberships.create!(user: users(:two), email: users(:two).email, role: :collaborator)
    sign_in users(:two)

    post project_milestones_url(project), params: { milestone: { name: "Release prep", status: "current" } }
    milestone = project.milestones.last
    post project_milestone_milestone_items_url(project, milestone), params: { milestone_item: { name: "Run QA" } }
    item = milestone.milestone_items.last
    patch project_milestone_milestone_item_url(project, milestone, item), params: { milestone_item: { completed: true } }

    assert_equal users(:two), project.project_activities.find_by(trackable: milestone).user
    assert_equal "completed", project.project_activities.find_by(trackable: item).action

    sign_out users(:two)
    sign_in users(:one)
    get friendly_project_url(users(:one).username, project.slug)
    assert_select "[data-testid='work-attribution']", text: /Steve J\..*added milestone.*Release prep/m
    assert_select "[data-testid='work-attribution']", text: /Steve J\..*completed deliverable.*Run QA/m

    get client_project_url(project.share_token)
    assert_select "body", text: /Project team: Alex M\. and Steve J\./
    assert_select "[data-testid='work-attribution']", text: /Steve J\..*completed deliverable.*Run QA/m
  end

  test "creator can rename a milestone deliverable" do
    sign_in users(:one)
    project = projects(:public_website)
    milestone = milestones(:authentication)
    item = milestone_items(:login)

    patch project_milestone_milestone_item_url(project, milestone, item), params: { milestone_item: { name: "Create polished landing page" } }

    assert_redirected_to friendly_project_url(project.creator.username, project.slug, open_milestone: milestone.id, anchor: "milestone-#{milestone.id}")
    assert_equal "Create polished landing page", item.reload.name
  end

  test "creator can move milestones up and down without changing their statuses" do
    sign_in users(:one)
    project = projects(:public_website)
    first = milestones(:setup)
    second = milestones(:authentication)
    original_statuses = project.milestones.pluck(:id, :status).to_h

    patch move_project_milestone_url(project, second), params: { direction: "up" }

    assert_redirected_to friendly_project_url(project.creator.username, project.slug, open_milestone: second.id, anchor: "milestone-#{second.id}")
    assert_equal [ second.id, first.id ], project.milestones.reload.pluck(:id)
    assert_equal [ 1, 2 ], project.milestones.pluck(:position)
    assert_equal original_statuses, project.milestones.pluck(:id, :status).to_h

    patch move_project_milestone_url(project, second), params: { direction: "down" }

    assert_equal [ first.id, second.id ], project.milestones.reload.pluck(:id)
    assert_equal [ 1, 2 ], project.milestones.pluck(:position)
  end

  test "milestone move controls render with plan boundaries disabled" do
    sign_in users(:one)
    project = projects(:public_website)

    get friendly_project_url(project.creator.username, project.slug)

    assert_response :success
    assert_select "[data-testid='milestone-order-wrapper'].relative.pl-12", count: 2
    assert_select "[data-testid='milestone-order-wrapper'] > [aria-label^='Reorder'].absolute.left-0.flex-col", count: 2
    assert_select "[data-testid='milestone-order-wrapper'] > details[data-testid='creator-milestone']", count: 2
    assert_select "form[action='#{move_project_milestone_path(project, milestones(:setup))}'] button[aria-label='Move Project setup up'][disabled]", count: 1
    assert_select "form[action='#{move_project_milestone_path(project, milestones(:setup))}'] button[aria-label='Move Project setup down']:not([disabled])", count: 1
    assert_select "form[action='#{move_project_milestone_path(project, milestones(:authentication))}'] button[aria-label='Move Authentication up']:not([disabled])", count: 1
    assert_select "form[action='#{move_project_milestone_path(project, milestones(:authentication))}'] button[aria-label='Move Authentication down'][disabled]", count: 1
  end

  test "creator can check and uncheck all milestone items" do
    sign_in users(:one)
    project = projects(:public_website)
    milestone = milestones(:authentication)

    patch bulk_update_project_milestone_milestone_items_url(project, milestone), params: { completed: true }
    assert milestone.milestone_items.reload.all?(&:completed?)

    patch bulk_update_project_milestone_milestone_items_url(project, milestone), params: { completed: false }
    assert milestone.milestone_items.reload.none?(&:completed?)
  end

  test "creator can move milestone items up and down without changing completion" do
    sign_in users(:one)
    project = projects(:public_website)
    milestone = milestones(:authentication)
    first = milestone_items(:login)
    second = milestone.milestone_items.create!(name: "Confirm password reset", position: 2)
    third = milestone.milestone_items.create!(name: "Verify account email", position: 3, completed: true)
    original_completion = milestone.milestone_items.pluck(:id, :completed).to_h

    patch move_project_milestone_milestone_item_url(project, milestone, third), params: { direction: "up" }

    assert_redirected_to friendly_project_url(project.creator.username, project.slug, open_milestone: milestone.id, anchor: "milestone-#{milestone.id}")
    assert_equal [ first.id, third.id, second.id ], milestone.milestone_items.reload.pluck(:id)
    assert_equal [ 1, 2, 3 ], milestone.milestone_items.pluck(:position)
    assert_equal original_completion, milestone.milestone_items.pluck(:id, :completed).to_h

    patch move_project_milestone_milestone_item_url(project, milestone, third), params: { direction: "down" }

    assert_equal [ first.id, second.id, third.id ], milestone.milestone_items.reload.pluck(:id)
  end

  test "milestone item move controls render with list boundaries disabled" do
    sign_in users(:one)
    project = projects(:public_website)
    milestone = milestones(:authentication)
    first = milestone_items(:login)
    second = milestone.milestone_items.create!(name: "Confirm password reset", position: 2)

    get friendly_project_url(project.creator.username, project.slug, open_milestone: milestone.id)

    assert_response :success
    assert_select "form[action='#{move_project_milestone_milestone_item_path(project, milestone, first)}'] button[aria-label='Move #{first.name} up'][disabled]", count: 1
    assert_select "form[action='#{move_project_milestone_milestone_item_path(project, milestone, first)}'] button[aria-label='Move #{first.name} down']:not([disabled])", count: 1
    assert_select "form[action='#{move_project_milestone_milestone_item_path(project, milestone, second)}'] button[aria-label='Move #{second.name} up']:not([disabled])", count: 1
    assert_select "form[action='#{move_project_milestone_milestone_item_path(project, milestone, second)}'] button[aria-label='Move #{second.name} down'][disabled]", count: 1
  end

  test "finishing the last milestone redirects to the dollar celebration" do
    sign_in users(:one)
    project = projects(:public_website)
    milestone = milestones(:authentication)

    assert_not project.complete?
    patch project_milestone_url(project, milestone), params: { milestone: { status: "completed" } }

    assert project.reload.complete?
    assert milestone.milestone_items.reload.all?(&:completed?)
    assert_redirected_to friendly_project_url(project.creator.username, project.slug, celebrate: "1", open_milestone: milestone.id, anchor: "milestone-#{milestone.id}")
    follow_redirect!
    assert_select "[data-controller='celebration'].dollar-celebration", count: 1
    assert_select "[role='status']", text: /Project complete! You did it\./
    assert_select "details#milestone-#{milestone.id}[open]"
  end


  test "reopening a completed milestone reopens its deliverables and remains consistent after refresh" do
    sign_in users(:one)
    project = projects(:public_website)
    milestone = milestones(:setup)
    assert_predicate milestone, :completed?

    patch project_milestone_url(project, milestone), params: { milestone: { status: "current" } }

    assert_predicate milestone.reload, :current?
    assert milestone.milestone_items.reload.none?(&:completed?)
    get friendly_project_url(project.creator.username, project.slug, open_milestone: milestone.id)
    assert_response :success
    assert_select "details#milestone-#{milestone.id}", text: /0\/1 done/
    assert_operator project.reload.progress_percentage, :<, 100
  end

  test "completing the current milestone promotes the next upcoming milestone" do
    sign_in users(:one)
    project = projects(:public_website)
    current_milestone = milestones(:authentication)
    next_milestone = project.milestones.create!(name: "Launch", status: :upcoming, position: 3)

    patch project_milestone_url(project, current_milestone), params: { milestone: { status: "completed" } }

    assert_predicate current_milestone.reload, :completed?
    assert_predicate next_milestone.reload, :current?
    assert_not project.reload.complete?
  end

  test "collaborator checks off an item from the tracker without leaving it" do
    project = projects(:public_website)
    project.project_memberships.find_by!(user: users(:two)).update!(role: :collaborator)
    milestone = milestones(:authentication)
    item = milestone_items(:login)
    sign_in users(:two)

    get client_project_url(project.share_token)
    assert_select "turbo-frame#project-tracker form[data-turbo-frame='project-tracker'] button[aria-label='Mark Build login flow complete']"

    patch project_milestone_milestone_item_url(project, milestone, item), params: { milestone_item: { completed: true }, return_to: "tracker" }

    assert item.reload.completed?
    assert_redirected_to client_project_url(project.share_token, selected_milestone: milestone.id)
  end

  test "viewers cannot check off tracker items" do
    project = projects(:public_website)
    milestone = milestones(:authentication)
    item = milestone_items(:login)
    sign_in users(:two)

    get client_project_url(project.share_token)
    assert_select "button[aria-label='Mark Build login flow complete']", count: 0

    patch project_milestone_milestone_item_url(project, milestone, item), params: { milestone_item: { completed: true }, return_to: "tracker" }
    assert_not item.reload.completed?
  end

  test "creator can roll back a milestone with a recorded shipped state" do
    sign_in users(:one)
    project = projects(:public_website)
    installation = users(:one).github_installations.first || users(:one).github_installations.create!(
      installation_id: SecureRandom.random_number(1_000_000), account_id: 1, account_login: "alex-gh", account_type: "User", repository_selection: "all", permissions: {}
    )
    project.github_repository || project.create_github_repository!(github_installation: installation, repository_id: SecureRandom.random_number(1_000_000), owner: "alex-gh", name: project.suggested_repository_name, html_url: "https://github.com/alex-gh/x", private: true, source: :created)
    build = project.autonomous_build || project.create_autonomous_build!(state: :ready)
    build.build_environment || build.create_build_environment!(provider: :codespace, status: :ready, repo_full_name: "alex-gh/#{project.suggested_repository_name}", branch: "master", external_id: "space-1")
    milestone = milestones(:authentication)
    milestone.update!(shipped_commit_sha: "abc123")

    fake_client = Object.new
    fake_client.define_singleton_method(:update_branch_ref) { |*, **| nil }
    with_github_client(fake_client) do
      post rollback_project_milestone_url(project, milestone)
    end

    assert_redirected_to friendly_project_url(project.creator.username, project.slug, open_milestone: milestone.id, anchor: "milestone-#{milestone.id}")
    assert_match(/Rolled back/, flash[:notice])
  end

  test "rollback shows a friendly error when the milestone has no recorded shipped state" do
    sign_in users(:one)
    project = projects(:public_website)
    milestone = milestones(:authentication)

    post rollback_project_milestone_url(project, milestone)

    assert_redirected_to friendly_project_url(project.creator.username, project.slug, open_milestone: milestone.id, anchor: "milestone-#{milestone.id}")
    assert_match(/no recorded shipped state/, flash[:alert])
  end

  private

  def with_github_client(fake)
    original_new = Github::Client.method(:new)
    Github::Client.define_singleton_method(:new) { |*| fake }
    yield
  ensure
    Github::Client.define_singleton_method(:new, original_new)
  end
end
