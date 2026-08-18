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
    assert_select "button.theme-toggle[data-action='theme#toggle']", count: 1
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

  test "creator can edit and save generated requirements from the file page" do
    project = projects(:public_website)
    project.resources.attach(
      io: StringIO.new("# Original requirements"),
      filename: "website-refresh-requirements.md",
      content_type: "text/markdown"
    )
    attachment = project.resources.attachments.last
    attachment.update!(resource_type: "requirements")
    original_blob = attachment.blob
    sign_in users(:one)

    get project_project_resource_url(project, attachment)

    assert_response :success
    assert_select "form[action='#{project_project_resource_path(project, attachment)}'] textarea[name='content']", text: /Original requirements/
    assert_select "input[type='submit'][value='Save changes']"

    updated_document = "# Updated requirements\n\n- Let users edit the generated file."
    assert_no_difference("ActiveStorage::Attachment.count") do
      patch project_project_resource_url(project, attachment), params: { content: updated_document }
    end

    assert_redirected_to project_project_resource_url(project, attachment)
    assert_equal updated_document, attachment.reload.download
    assert_not_equal original_blob.id, attachment.blob_id
    assert_equal "requirements", attachment.resource_type
    assert_equal "text/markdown", attachment.content_type
  end

  test "binary encoded requirements are normalized to UTF-8 for editing" do
    project = projects(:public_website)
    project.resources.attach(
      io: StringIO.new("# Caf\xC3\xA9 requirements".b),
      filename: "cafe-requirements.md",
      content_type: "text/markdown"
    )
    attachment = project.resources.attachments.last
    attachment.update!(resource_type: "requirements")
    sign_in users(:one)

    get project_project_resource_url(project, attachment)

    assert_response :success
    assert_select "textarea[name='content']", text: /Café requirements/
  end

  test "clients can view generated requirements but cannot edit them" do
    project = projects(:public_website)
    project.resources.attach(
      io: StringIO.new("# Client-visible requirements"),
      filename: "website-refresh-requirements.md",
      content_type: "text/markdown"
    )
    attachment = project.resources.attachments.last
    attachment.update!(resource_type: "requirements")
    sign_in users(:two)

    get project_project_resource_url(project, attachment)

    assert_response :success
    assert_select "pre", text: /Client-visible requirements/
    assert_select "textarea[name='content']", count: 0

    patch project_project_resource_url(project, attachment), params: { content: "Changed by client" }

    assert_response :not_found
    assert_equal "# Client-visible requirements", attachment.reload.download
  end

  test "generated requirements cannot be saved blank" do
    project = projects(:public_website)
    project.resources.attach(
      io: StringIO.new("# Keep me"),
      filename: "website-refresh-requirements.md",
      content_type: "text/markdown"
    )
    attachment = project.resources.attachments.last
    attachment.update!(resource_type: "requirements")
    sign_in users(:one)

    patch project_project_resource_url(project, attachment), params: { content: "   " }

    assert_response :unprocessable_content
    assert_select "[role='status']", text: /Requirements cannot be blank\./
    assert_equal "# Keep me", attachment.reload.download
  end

  test "project video uploads are rejected in favor of milestone video links" do
    project = projects(:public_website)
    sign_in users(:one)

    patch project_url(project), params: { project: { resources: [
      fixture_file_upload("project-resource.txt", "video/mp4", binary: true)
    ] } }

    assert_response :unprocessable_content
    assert_select "body", text: /must be a JPEG, PNG, WebP, or PDF/
  end
end
