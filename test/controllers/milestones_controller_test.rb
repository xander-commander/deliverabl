require "test_helper"

class MilestonesControllerTest < ActionDispatch::IntegrationTest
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

  test "creator can check and uncheck all milestone items" do
    sign_in users(:one)
    project = projects(:public_website)
    milestone = milestones(:authentication)

    patch bulk_update_project_milestone_milestone_items_url(project, milestone), params: { completed: true }
    assert milestone.milestone_items.reload.all?(&:completed?)

    patch bulk_update_project_milestone_milestone_items_url(project, milestone), params: { completed: false }
    assert milestone.milestone_items.reload.none?(&:completed?)
  end

  test "finishing the last milestone redirects to the dollar celebration" do
    sign_in users(:one)
    project = projects(:public_website)
    milestone = milestones(:authentication)

    assert_not project.complete?
    patch project_milestone_url(project, milestone), params: { milestone: { status: "completed" } }

    assert project.reload.complete?
    assert_redirected_to friendly_project_url(project.creator.username, project.slug, celebrate: "1", open_milestone: milestone.id, anchor: "milestone-#{milestone.id}")
    follow_redirect!
    assert_select "[data-controller='celebration'].dollar-celebration", count: 1
    assert_select "[role='status']", text: /Project complete! You did it\./
    assert_select "details#milestone-#{milestone.id}[open]"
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
end
