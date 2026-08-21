require "test_helper"

class ChangeRequestsControllerTest < ActionDispatch::IntegrationTest
  test "creator submits a change request" do
    project = projects(:public_website)
    sign_in users(:one)

    assert_difference -> { project.change_requests.count }, 1 do
      post project_change_requests_url(project), params: { change_request: { kind: "feature", description: "Add a dark mode toggle.", desired_outcome: "Users can switch themes from settings." } }
    end

    assert_redirected_to project_url(project)
    change_request = project.change_requests.last
    assert_equal "feature", change_request.kind
    assert_equal users(:one), change_request.user
  end

  test "rejects a blank request" do
    project = projects(:public_website)
    sign_in users(:one)

    assert_no_difference -> { project.change_requests.count } do
      post project_change_requests_url(project), params: { change_request: { kind: "fix", description: "" } }
    end

    assert_redirected_to project_url(project)
  end

  test "attaches the selected project notes to the new change request" do
    project = projects(:public_website)
    note = project.project_notes.create!(user: users(:one), body: "Customers can't find the export button")
    sign_in users(:one)

    post project_change_requests_url(project), params: { change_request: { kind: "fix", description: "Fix the export flow", note_ids: [ note.id ] } }

    assert_equal [ note ], project.change_requests.last.project_notes
  end

  test "the dashboard offers checking one or more existing project notes without altering the description field" do
    project = projects(:public_website)
    project.update!(autonomous_build_enabled: true)
    note_one = project.project_notes.create!(user: users(:one), body: "Customers can't find the export button")
    note_two = project.project_notes.create!(user: users(:one), body: "Add a bulk delete action")
    sign_in users(:one)

    get project_url(project)

    assert_response :success
    assert_select "textarea#change_request_description_fix"
    assert_select "input[type='checkbox'][name='change_request[note_ids][]'][value='#{note_one.id}']"
    assert_select "input[type='checkbox'][name='change_request[note_ids][]'][value='#{note_two.id}']"
  end

  test "no kind's questions (or the rest of the form) show until the user picks one" do
    project = projects(:public_website)
    project.update!(autonomous_build_enabled: true)
    sign_in users(:one)

    get project_url(project)

    assert_response :success
    assert_select "input[type='radio'][name='change_request[kind]'][checked]", count: 0
    assert_select "div[data-kind-fields='fix'][hidden] textarea[disabled]", minimum: 1
    assert_select "div[data-kind-fields='feature'][hidden] textarea[disabled]", minimum: 1
    assert_select "div[data-kind-fields='design'][hidden] textarea[disabled]", minimum: 1
    assert_select "#change-request-rest[hidden]"
    assert_select "textarea#change_request_inspiration_reference_design"
    assert_select "textarea#change_request_inspiration_reference_feature"
  end
end
