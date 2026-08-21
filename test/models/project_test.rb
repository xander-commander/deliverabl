require "test_helper"

class ProjectTest < ActiveSupport::TestCase
  test "builder repository name is GitHub safe" do
    project = projects(:public_website)
    project.name = "  SignalNest: Client Portal!  "

    assert_equal "signalnest-client-portal", project.suggested_repository_name
  end

  test "autonomous? stays true even after the AutonomousBuild record is destroyed and reset" do
    project = projects(:public_website)
    Autonomous::BuildOrchestrator.start!(project)
    assert project.autonomous?

    project.autonomous_build.destroy!

    assert project.reload.autonomous?
  end

  test "only completed projects can be published to a portfolio" do
    project = projects(:public_website)

    project.show_on_portfolio = true

    assert_not project.valid?
    assert_includes project.errors[:show_on_portfolio], "is only available for completed projects"
  end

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

  test "completing the last deliverable completes its milestone and project progress" do
    project = projects(:public_website)
    milestone_items(:login).update!(completed: true)

    assert_predicate milestones(:authentication).reload, :completed?
    assert_equal 100, project.reload.progress_percentage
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

  test "project materials allow at most five images and ten PDF or CSV documents" do
    project = users(:one).projects.build(name: "Material limits", project_kind: :personal_project)
    6.times do |index|
      project.resources.attach(io: StringIO.new("image"), filename: "image-#{index}.png", content_type: "image/png")
    end
    11.times do |index|
      if index.even?
        project.resources.attach(io: StringIO.new("pdf"), filename: "brief-#{index}.pdf", content_type: "application/pdf")
      else
        project.resources.attach(io: StringIO.new("Task\nItem #{index}"), filename: "brief-#{index}.csv", content_type: "text/csv")
      end
    end

    assert_not project.valid?
    assert_includes project.errors[:resources], "can include at most 5 images per project"
    assert_includes project.errors[:resources], "can include at most 10 PDF or CSV documents per project"
  end

  test "project link must use http or https" do
    project = projects(:public_website)
    project.resource_url = "javascript:alert(1)"

    assert_not project.valid?
    assert_includes project.errors[:resource_url], "must start with http:// or https://"
  end
end
