require "test_helper"

class ProjectResourcesControllerTest < ActionDispatch::IntegrationTest
  test "authorized user can view an image resource in the browser" do
    project = projects(:public_website)
    project.resources.attach(
      io: File.open(Rails.root.join("public/icon.png")),
      filename: "icon.png",
      content_type: "image/png"
    )
    attachment = project.resources.attachments.last
    sign_in users(:one)

    get project_project_resource_url(project, attachment)

    assert_response :success
    assert_select "h1", "icon.png"
    assert_select "a[href='#{friendly_project_path(project.creator.username, project.slug)}']", text: "Back to project"
    assert_select "a[href='#{client_project_path(project.share_token)}']", text: "Back to tracker"
    assert_select "img"
  end

  test "creator can delete a project resource but a client cannot" do
    project = projects(:public_website)
    project.resources.attach(io: File.open(Rails.root.join("public/icon.png")), filename: "icon.png", content_type: "image/png")
    attachment = project.resources.attachments.last

    sign_in users(:two)
    assert_no_difference("ActiveStorage::Attachment.count") do
      delete project_project_resource_url(project, attachment)
    end
    assert_response :not_found

    sign_out users(:two)
    sign_in users(:one)
    assert_difference("ActiveStorage::Attachment.count", -1) do
      delete project_project_resource_url(project, attachment)
    end
    assert_redirected_to friendly_project_url(project.creator.username, project.slug)
  end

  test "project videos can be previewed and appear on the client tracker" do
    project = projects(:public_website)
    project.resources.attach(
      io: File.open(Rails.root.join("test/fixtures/files/project-resource.txt")),
      filename: "walkthrough.mp4",
      content_type: "video/mp4"
    )
    attachment = project.resources.attachments.last
    sign_in users(:one)

    get project_project_resource_url(project, attachment)
    assert_response :success
    assert_select "video[controls]"

    get client_project_url(project.share_token)
    assert_response :success
    assert_select "section[aria-labelledby='tracker-media-heading'] video[controls]"
  end
end
