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

  test "milestone accepts a hosted video link and rejects unsafe URLs" do
    milestone = milestones(:authentication)
    milestone.video_url = "https://youtube.com/watch?v=demo"
    assert milestone.valid?

    milestone.video_url = "javascript:alert(1)"
    assert_not milestone.valid?
    assert_includes milestone.errors[:video_url], "must start with http:// or https://"
  end
end
