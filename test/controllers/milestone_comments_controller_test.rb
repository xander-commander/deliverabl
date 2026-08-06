require "test_helper"

class MilestoneCommentsControllerTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    @project = projects(:public_website)
    @project.update!(client_access: :view_and_comment)
    @milestone = milestones(:setup)
  end

  test "invited client can comment on a milestone" do
    sign_in users(:two)

    assert_enqueued_emails 1 do
      assert_difference("MilestoneComment.count", 1) do
        post project_milestone_milestone_comments_url(@project, @milestone), params: { milestone_comment: { body: "Could we review the final colors?" } }
      end
    end

    comment = MilestoneComment.order(:created_at).last
    assert_equal users(:two), comment.user
    assert_redirected_to client_project_url(@project.share_token, anchor: "milestone-comments-#{@milestone.id}")
  end

  test "creator can comment and client commenting can be disabled" do
    sign_in users(:one)

    assert_difference("MilestoneComment.count", 1) do
      post project_milestone_milestone_comments_url(@project, @milestone), params: { milestone_comment: { body: "The revised version is ready." } }
    end

    @project.update!(client_access: :view_only)
    assert_no_difference("MilestoneComment.count") do
      post project_milestone_milestone_comments_url(@project, @milestone), params: { milestone_comment: { body: "This should be blocked." } }
    end
    assert_redirected_to project_url(@project, anchor: "milestone-comments-#{@milestone.id}")
  end

  test "uninvited users cannot comment" do
    sign_in users(:admin)

    assert_no_difference("MilestoneComment.count") do
      post project_milestone_milestone_comments_url(@project, @milestone), params: { milestone_comment: { body: "Unauthorized" } }
    end
    assert_redirected_to dashboard_url
  end

  test "authors can edit their comments and creator can delete them" do
    comment = @milestone.milestone_comments.create!(user: users(:two), body: "Original feedback")
    sign_in users(:two)

    patch project_milestone_milestone_comment_url(@project, @milestone, comment), params: { milestone_comment: { body: "Updated feedback" } }
    assert_equal "Updated feedback", comment.reload.body

    sign_out users(:two)
    sign_in users(:one)
    assert_difference("MilestoneComment.count", -1) do
      delete project_milestone_milestone_comment_url(@project, @milestone, comment)
    end
  end

  test "client cannot edit someone else's comment" do
    comment = @milestone.milestone_comments.create!(user: users(:one), body: "Creator update")
    sign_in users(:two)

    patch project_milestone_milestone_comment_url(@project, @milestone, comment), params: { milestone_comment: { body: "Changed" } }

    assert_equal "Creator update", comment.reload.body
  end
end
