require "test_helper"

class ProjectTest < ActiveSupport::TestCase
  test "all projects are forced private" do
    project = projects(:public_website)
    project.visibility = :public_link
    project.save!
    assert project.private_project?
  end

  test "matching invited client can access a private project" do
    assert projects(:private_app).client_authorized?(users(:two))
  end

  test "progress is based on completed milestones" do
    assert_equal 50, projects(:public_website).progress_percentage
  end

  test "completing a deliverable increases progress before the milestone is complete" do
    project = projects(:public_website)
    milestone_items(:login).update!(completed: true)

    assert_equal 75, project.reload.progress_percentage
  end
end
