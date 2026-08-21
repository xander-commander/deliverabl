require "test_helper"

class ProjectMailerTest < ActionMailer::TestCase
  test "milestone comment email identifies the author and milestone" do
    comment = milestones(:setup).milestone_comments.create!(user: users(:two), body: "Can we review this together?")
    email = ProjectMailer.with(project: projects(:public_website), comment: comment, email: users(:one).email).milestone_comment_added

    assert_equal [ users(:one).email ], email.to
    assert_equal "New comment on Project setup", email.subject
    assert_includes email.text_part.body.to_s, "Steve J. commented on Project setup"
    assert_includes email.text_part.body.to_s, "Can we review this together?"
  end


  test "autonomous build ready email links to the project" do
    project = projects(:public_website)
    email = ProjectMailer.with(project: project).autonomous_build_ready

    assert_equal [ project.creator.email ], email.to
    assert_equal "Website Refresh is ready", email.subject
    assert_includes email.text_part.body.to_s, "has been built, deployed, and independently verified"
  end

  test "daily recap identifies each actor and links to the tracker" do
    project = projects(:public_website)
    activities = [ project.record_activity(users(:one), "updated", "project settings", project.name) ]
    email = ProjectMailer.with(project: project, email: users(:two).email, activities: activities).daily_activity_recap

    assert_equal "Daily activity recap for Website Refresh", email.subject
    assert_includes email.text_part.body.to_s, "Alex M. updated the project settings"
    assert_includes email.text_part.body.to_s, "/p/#{project.share_token}"
  end
end
