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
end
