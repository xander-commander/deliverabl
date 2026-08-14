require "test_helper"

class NotificationsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @project = projects(:public_website)
    @activity = @project.record_activity(users(:two), "created", "comment", "Authentication")
    @notification = users(:one).notifications.find_by!(project_activity: @activity)
    sign_in users(:one)
  end

  test "lists notifications with a project link" do
    get notifications_url

    assert_response :success
    assert_select "article", text: /Steve J.*commented on milestone.*Authentication/m
    assert_select "a[href='#{friendly_project_path(@project.creator.username, @project.slug)}']", text: /View project tracker/
  end

  test "marks one or all notifications read and deletes them" do
    patch notification_url(@notification)
    assert @notification.reload.read?

    @notification.update!(read_at: nil)
    patch mark_all_read_notifications_url
    assert @notification.reload.read?

    delete notification_url(@notification)
    assert_not Notification.exists?(@notification.id)
  end

  test "marking the top notification unread does not reorder notifications with matching timestamps" do
    shared_timestamp = 1.hour.ago.change(usec: 0)
    @notification.update!(created_at: shared_timestamp)
    second_notification = users(:one).notifications.create!(
      project: @project,
      title: "A second notification",
      created_at: shared_timestamp
    )
    expected_actions = [ notification_path(second_notification), notification_path(@notification) ]

    patch mark_all_read_notifications_url
    patch notification_url(second_notification)
    get notifications_url

    listed_actions = css_select("article").map { |article| article.at_css("form")["action"] }
    assert_equal expected_actions, listed_actions
    assert_not second_notification.reload.read?
  end

  test "demo collaborators receive notifications for new project activity" do
    demo_collaborator = users(:two)
    demo_collaborator.update!(demo_account: true, demo_expires_at: 1.hour.from_now)

    activity = @project.record_activity(users(:one), "completed", "milestone", "Launch")

    assert demo_collaborator.notifications.exists?(project_activity: activity)
  end
end
