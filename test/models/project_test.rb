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

  test "project names create friendly slugs that are unique per creator" do
    first = users(:one).projects.create!(name: "Product Launch", project_kind: :personal_project)
    duplicate = users(:one).projects.new(name: "Product Launch!", project_kind: :personal_project)
    another_user_project = users(:two).projects.new(name: "Product Launch", project_kind: :personal_project)

    assert_equal "product-launch", first.slug
    assert_not duplicate.valid?
    assert_includes duplicate.errors[:name], "is already in use in your workspace"
    assert another_user_project.valid?
  end
end
