class DailyProjectActivityRecapJob < ApplicationJob
  queue_as :background

  def perform(since: 24.hours.ago)
    Project.where(project_kind: [ :client_project, :coop_project ])
      .joins(:project_activities)
      .where(project_activities: { occurred_at: since..Time.current })
      .where.not(creator_id: User.where(demo_account: true).select(:id))
      .includes(:creator, :project_memberships, :project_subscriptions)
      .distinct
      .find_each do |project|
        activities = project.project_activities.includes(:user)
          .where(occurred_at: since..Time.current)
          .where("(subject IN (?, ?) AND action = ?) OR subject = ?", "milestone", "project", "completed", "comment")
          .reorder(occurred_at: :asc).to_a
        next if activities.empty?

        project.daily_recap_recipients.each do |email|
          ProjectMailer.with(project: project, email: email, activities: activities).daily_activity_recap.deliver_now
        end
      end
  end
end
