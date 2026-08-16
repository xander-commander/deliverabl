require "test_helper"

class JiraImportsControllerTest < ActionDispatch::IntegrationTest
  test "creator sees Jira export directions and CSV upload" do
    project = projects(:public_website)
    sign_in users(:one)

    get project_jira_import_url(project)

    assert_response :success
    assert_select "h1", text: "Import from Jira"
    assert_select "ol", text: /Navigate to Jira\.com.*either the sidebar or the Spaces area.*Click List.*click the ••• menu.*Choose Export.*CSV – all fields.*Jira will create the CSV file/m
    assert_select "ol li", count: 6
    (1..6).each do |step|
      assert_select "img[src*='jira_import/step_#{step}_jira'][loading='lazy'][decoding='async']"
    end
    assert_select "button[data-action='dialog#open'][aria-label^='View larger:']", count: 6
    assert_select "dialog[data-dialog-target='dialog'][aria-label^='Enlarged screenshot:']", count: 6
    assert_select "button[data-action='dialog#close'][aria-label='Close enlarged screenshot']", count: 6
    assert_select "a[href^='https://support.atlassian.com/jira/']", count: 0
    assert_select "form[action='#{project_jira_import_path(project)}'][data-controller='file-picker']" do
      assert_select "input[name='jira_csv'][type='file'][accept*='.csv']"
      assert_select "label[for='jira_csv']", text: "Select Jira CSV"
      assert_select "input[type='submit'][value='Upload Jira CSV'][disabled]"
    end
  end

  test "creator uploads a Jira CSV as a project planning source" do
    project = projects(:public_website)
    sign_in users(:one)
    upload = fixture_file_upload("jira-export.csv", "text/csv")

    assert_difference([ "project.resources.count", "project.project_activities.count" ], 1) do
      post project_jira_import_url(project), params: { jira_csv: upload }
    end

    assert_redirected_to project_jira_import_url(project)
    follow_redirect!
    assert_select "[data-testid='imported-jira-files']", text: /jira-export\.csv.*Ready/m
    assert_select "a[href='#{new_project_project_plan_path(project)}']", text: /Use imported work to create milestones/

    document = project.reload.resources.attachments.find { |attachment| attachment.filename.to_s == "jira-export.csv" }
    assert document
    assert_equal "text/csv", document.content_type
    assert_includes document.blob.metadata.fetch(Ai::ExtractDocumentText::CACHE_TEXT_KEY), "DEL-101 | Import customer feedback | In Progress"
    assert_equal "CSV", project.project_activities.first.subject
  end

  test "Jira import rejects non CSV files" do
    project = projects(:public_website)
    sign_in users(:one)
    upload = fixture_file_upload("project-requirements.pdf", "application/pdf", binary: true)

    assert_no_difference("project.resources.count") do
      post project_jira_import_url(project), params: { jira_csv: upload }
    end

    assert_redirected_to project_jira_import_url(project)
    assert_equal "Jira imports must be CSV files.", flash[:alert]
  end

  test "another user cannot access a creator Jira import" do
    sign_in users(:two)

    get project_jira_import_url(projects(:public_website))

    assert_response :not_found
  end
end
