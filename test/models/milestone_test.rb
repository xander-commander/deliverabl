require "test_helper"

class MilestoneTest < ActiveSupport::TestCase
  test "records and clears the completion time with status" do
    milestone = milestones(:authentication)

    milestone.update!(status: :completed)
    assert milestone.completed_at.present?

    milestone.update!(status: :current)
    assert_nil milestone.completed_at
  end

  test "milestone uploads reject videos" do
    milestone = milestones(:authentication)
    milestone.screenshots.attach(io: StringIO.new("video"), filename: "update.mp4", content_type: "video/mp4")

    assert_not milestone.valid?
    assert_includes milestone.errors[:screenshots], "must be a JPEG, PNG, or WebP image"
  end
end
