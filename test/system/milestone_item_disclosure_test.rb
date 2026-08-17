require "application_system_test_case"

class MilestoneItemDisclosureTest < ApplicationSystemTestCase
  test "view details only appears when the milestone item title is truncated" do
    project = users(:one).projects.create!(name: "Disclosure cue verification", project_kind: :personal_project)
    milestone = project.milestones.create!(name: "Build", status: :current, position: 1)
    short_item = milestone.milestone_items.create!(name: "Create repository", position: 1)
    long_item = milestone.milestone_items.create!(
      name: "Document the complete account onboarding, workspace invitation, permissions, notification, recovery, and first-project setup experience",
      position: 2
    )
    log_in

    visit friendly_project_path(project.creator.username, project.slug, open_milestone: milestone.id)

    within "[data-item-id='#{short_item.id}']" do
      assert_selector "[data-milestone-item-disclosure-target='cue'][hidden]", text: "View details", visible: :all
    end
    within "[data-item-id='#{long_item.id}']" do
      assert_selector "[data-milestone-item-disclosure-target='cue']:not([hidden])", text: "View details", visible: true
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
end
