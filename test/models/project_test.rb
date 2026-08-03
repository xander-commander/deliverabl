require "test_helper"

class ProjectTest < ActiveSupport::TestCase
  test "matching invited client can access a private project" do
    assert projects(:private_app).client_authorized?(users(:two))
  end

  test "progress is based on completed milestones" do
    assert_equal 50, projects(:public_website).progress_percentage
  end

  test "hourly earnings use hours and hourly rate" do
    assert_equal 1250, projects(:public_website).amount_earned
  end
end
