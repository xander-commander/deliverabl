require "test_helper"

class MilestoneCommentTest < ActiveSupport::TestCase
  test "requires a body no longer than 2000 characters" do
    comment = milestones(:setup).milestone_comments.new(user: users(:one), body: "")
    assert_not comment.valid?

    comment.body = "a" * 2_001
    assert_not comment.valid?

    comment.body = "A useful update"
    assert comment.valid?
  end
end
