require "test_helper"

class ProjectMailerTest < ActionMailer::TestCase
  test "project update includes useful status details in the email" do
    project = projects(:public_website)
    email = ProjectMailer.with(project: project, email: "client@example.com").project_updated

    assert_equal [ "client@example.com" ], email.to
    assert_equal "New update for Website Refresh", email.subject
    assert_includes email.html_part.body.to_s, "50% complete"
    assert_includes email.html_part.body.to_s, "Currently working on: Authentication"
    assert_includes email.html_part.body.to_s, "Build login flow"
    assert_includes email.html_part.body.to_s, "September 18, 2026"
    assert_includes email.text_part.body.to_s, "Currently working on: Authentication"
  end
end
