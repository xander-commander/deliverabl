require "test_helper"

class ProjectTest < ActiveSupport::TestCase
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

  test "hourly earnings use hours and hourly rate" do
    assert_equal 1250, projects(:public_website).amount_earned
  end

  test "payment prompt waits until project is shared and two milestones are complete" do
    project = projects(:public_website)
    assert_not project.payment_prompt_ready?

    project.milestones.create!(name: "Second complete milestone", status: :completed, position: 3)
    project.touch(:last_shared_at)

    assert project.payment_prompt_ready?
  end
end
