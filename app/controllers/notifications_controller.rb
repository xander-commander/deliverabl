class NotificationsController < ApplicationController
  before_action :authenticate_user!

  def index
    @notifications = current_user.notifications.includes(:project).recent_first
  end

  def update
    notification = current_user.notifications.find(params[:id])
    notification.update!(read_at: notification.read? ? nil : Time.current)
    redirect_to notifications_path
  end

  def destroy
    current_user.notifications.find(params[:id]).destroy!
    redirect_to notifications_path, notice: "Notification deleted."
  end

  def mark_all_read
    current_user.notifications.unread.update_all(read_at: Time.current, updated_at: Time.current)
    redirect_to notifications_path, notice: "All notifications marked as read."
  end

  def destroy_all
    current_user.notifications.destroy_all
    redirect_to notifications_path, notice: "All notifications deleted."
  end
end
