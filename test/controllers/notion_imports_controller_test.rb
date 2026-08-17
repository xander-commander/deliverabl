require "test_helper"

class NotionImportsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @project = projects(:public_website)
    sign_in users(:one)
  end

  test "creator sees Notion export help and PDF or CSV upload" do
    get project_notion_import_url(@project)

    assert_response :success
    assert_select "h1", text: "Import from Notion"
    assert_select "a[href='https://www.notion.com/help/export-your-content'][target='_blank'][rel='noopener noreferrer']", text: "How to export content from Notion →"
    assert_select "img", count: 0
    assert_select "form[action='#{project_notion_import_path(@project)}'][data-controller='file-picker']" do
      assert_select "input[name='notion_export'][type='file'][accept*='.pdf'][accept*='.csv']"
      assert_select "input[type='submit'][value='Upload Notion export'][disabled]"
    end
  end

  test "creator uploads a Notion PDF as an ordinary project resource with provenance" do
    upload = fixture_file_upload("project-requirements.pdf", "application/pdf", binary: true)

    assert_difference([ "@project.resources.count", "@project.project_activities.count" ], 1) do
      post project_notion_import_url(@project), params: { notion_export: upload }
    end

    assert_redirected_to project_notion_import_url(@project)
    document = @project.reload.resources.attachments.find { |attachment| attachment.filename.to_s == "project-requirements.pdf" }
    assert_equal @project.id, document.record_id
    assert_equal "notion_import", document.resource_type
    assert_equal "notion", document.blob.metadata["import_source"]
    follow_redirect!
    assert_select "[data-testid='imported-notion-files']", text: /project-requirements\.pdf.*Ready/m
  end

  test "creator uploads a Notion CSV through normal extraction" do
    upload = fixture_file_upload("jira-export.csv", "text/csv")

    assert_difference("@project.resources.count", 1) do
      post project_notion_import_url(@project), params: { notion_export: upload }
    end

    document = @project.reload.resources.attachments.find { |attachment| attachment.filename.to_s == "jira-export.csv" }
    assert_equal "notion_import", document.resource_type
    assert_includes document.blob.metadata.fetch(Ai::ExtractDocumentText::CACHE_TEXT_KEY), "DEL-101 | Import customer feedback | In Progress"
  end

  test "Notion import rejects unsupported files without attaching them" do
    upload = fixture_file_upload("project-resource.txt", "text/plain")

    assert_no_difference("@project.resources.count") do
      post project_notion_import_url(@project), params: { notion_export: upload }
    end

    assert_redirected_to project_notion_import_url(@project)
    assert_equal "Notion imports must be PDF or CSV files.", flash[:alert]
  end

  test "another user cannot access or upload to a creator Notion import" do
    sign_out users(:one)
    sign_in users(:two)

    get project_notion_import_url(@project)
    assert_response :not_found

    assert_no_difference("@project.resources.count") do
      post project_notion_import_url(@project), params: { notion_export: fixture_file_upload("jira-export.csv", "text/csv") }
    end
    assert_response :not_found
  end
end
