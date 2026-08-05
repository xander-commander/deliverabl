require "test_helper"

class MilestoneTest < ActiveSupport::TestCase
  test "records and clears the completion time with status" do
    milestone = milestones(:authentication)

    milestone.update!(status: :completed)
    assert milestone.completed_at.present?

    milestone.update!(status: :current)
    assert_nil milestone.completed_at
  end
end
