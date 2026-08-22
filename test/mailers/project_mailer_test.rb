require "test_helper"

class ProjectMailerTest < ActionMailer::TestCase
  test "autonomous build ready email links to the project" do
    project = projects(:public_website)
    email = ProjectMailer.with(project: project).autonomous_build_ready

    assert_equal [ project.creator.email ], email.to
    assert_equal "Website Refresh is ready", email.subject
    assert_includes email.text_part.body.to_s, "has been built, deployed, and independently verified"
  end
end
