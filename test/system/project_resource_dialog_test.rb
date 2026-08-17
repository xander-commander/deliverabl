require "application_system_test_case"

class ProjectResourceDialogTest < ApplicationSystemTestCase
  test "project resource deletion uses an in-app dialog" do
    project = users(:one).projects.create!(name: "Resource dialog verification", project_kind: :personal_project)
    project.resources.attach(io: StringIO.new("Project context"), filename: "project-context.txt", content_type: "text/plain")
    log_in

    visit friendly_project_path(project.creator.username, project.slug)
    find("button[aria-label='Delete project-context.txt']").click

    assert_selector "dialog[open]", text: /Delete this file\?.*project-context\.txt.*permanently removes/m
    click_button "Keep file"
    assert_no_selector "dialog[open]"
    assert project.reload.resources.attached?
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
