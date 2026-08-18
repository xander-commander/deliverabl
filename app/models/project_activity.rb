class ProjectActivity < ApplicationRecord
  belongs_to :project
  belongs_to :user, optional: true
  belongs_to :trackable, polymorphic: true, optional: true

  validates :action, :subject, :occurred_at, presence: true
  after_create_commit :create_notifications

  def sentence
    return "applied generated project plan" if action == "applied" && subject == "AI project plan"
    return "applied generated milestone proposal" if action == "applied" && subject == "AI milestone proposal"

    case [ action, subject ]
    when [ "created", "project" ] then "created the project #{quoted_detail}"
    when [ "created", "milestone" ] then "added milestone #{quoted_detail}"
    when [ "completed", "milestone" ] then "completed milestone #{quoted_detail}"
    when [ "updated", "milestone" ] then "updated milestone #{quoted_detail}"
    when [ "removed", "milestone" ] then "deleted milestone #{quoted_detail}"
    when [ "removed", "milestones" ] then "deleted all #{detail} milestones"
    when [ "created", "item" ] then "added deliverable #{quoted_detail}"
    when [ "completed", "item" ] then "completed deliverable #{quoted_detail}"
    when [ "updated", "item" ] then "updated deliverable #{quoted_detail}"
    when [ "removed", "item" ] then "deleted deliverable #{quoted_detail}"
    when [ "updated", "project notes" ] then "saved the project notes"
    when [ "created", "note" ] then "created a project note"
    when [ "removed", "note" ] then "deleted a project note"
    when [ "uploaded", "PDF" ] then "uploaded PDF #{quoted_detail}"
    when [ "uploaded", "CSV" ] then "uploaded CSV #{quoted_detail}"
    when [ "uploaded", "requirements" ] then "uploaded requirements #{quoted_detail}"
    when [ "created", "comment" ] then "commented on milestone #{quoted_detail}"
    when [ "updated", "comment" ] then "updated a comment on milestone #{quoted_detail}"
    when [ "removed", "comment" ] then "deleted a comment on milestone #{quoted_detail}"
    when [ "updated", "project resources" ] then "uploaded project resources"
    when [ "updated", "client access" ] then "updated client access"
    when [ "updated", "project settings" ] then "updated the project settings"
    when [ "invited", "viewer" ], [ "invited", "commenter" ], [ "invited", "collaborator" ] then "invited #{detail} as a #{subject}"
    when [ "changed access for", "viewer" ], [ "changed access for", "commenter" ], [ "changed access for", "collaborator" ] then "changed #{detail}’s access to #{subject}"
    when [ "removed", "member" ] then "revoked #{detail}’s access"
    when [ "viewed", "project" ] then "viewed the project tracker"
    when [ "completed", "project" ] then "completed the project #{quoted_detail}"
    else
      [ action, subject, detail.presence ].compact.join(" ")
    end
  end

  private

  def create_notifications
    return if project.personal_project?

    recipients = [ project.creator, *project.project_memberships.includes(:user).filter_map(&:user) ].uniq
    recipients.reject { |recipient| recipient == user }.each do |recipient|
      recipient.notifications.create!(project: project, project_activity: self, title: "#{user&.display_name || "Someone"} #{sentence}")
    end
  end

  def quoted_detail
    detail.present? ? "“#{detail}”" : ""
  end
end
