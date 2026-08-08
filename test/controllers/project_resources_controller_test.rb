require "test_helper"
require "zip"

class ProjectResourcesControllerTest < ActionDispatch::IntegrationTest
  test "authorized user can read a docx resource in the browser" do
    project = projects(:public_website)
    project.resources.attach(
      io: StringIO.new(docx_file("Project Scope", "Build the browser preview")),
      filename: "scope.docx",
      content_type: ProjectResourcesController::DOCX_CONTENT_TYPE
    )
    attachment = project.resources.attachments.last
    sign_in users(:one)

    get project_project_resource_url(project, attachment)

    assert_response :success
    assert_select "h1", "scope.docx"
    assert_select "a[href='#{friendly_project_path(project.creator.username, project.slug)}']", text: "Back to project"
    assert_select "a[href='#{client_project_path(project.share_token)}']", text: "Back to tracker"
    assert_select "article p", text: "Project Scope"
    assert_select "article p", text: "Build the browser preview"
  end

  test "creator can delete a project resource but a client cannot" do
    project = projects(:public_website)
    project.resources.attach(io: StringIO.new("Resource"), filename: "resource.txt", content_type: "text/plain")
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

  private

  def docx_file(*paragraphs)
    xml = %(<?xml version="1.0" encoding="UTF-8" standalone="yes"?><w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body>#{paragraphs.map { |text| "<w:p><w:r><w:t>#{text}</w:t></w:r></w:p>" }.join}</w:body></w:document>)
    Zip::OutputStream.write_buffer do |archive|
      archive.put_next_entry("word/document.xml")
      archive.write(xml)
    end.string
  end
end
