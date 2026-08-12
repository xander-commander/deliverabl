class ProjectApplication < ApplicationRecord
  belongs_to :opportunity, class_name: "Project", inverse_of: :project_applications
  belongs_to :participant_project, class_name: "Project", inverse_of: :source_application
  belongs_to :user
  has_one_attached :resume

  enum :status, { in_progress: 0, completed: 1, withdrawn: 2 }, default: :in_progress

  validates :user_id, uniqueness: { scope: :opportunity_id }
  validate :resume_is_pdf

  def sync_completion!
    finished = participant_project.complete?
    return if finished == completed?

    update!(status: finished ? :completed : :in_progress, completed_at: (Time.current if finished))
    ProjectMailer.with(application: self).application_completed.deliver_later if finished
  end

  private

  def resume_is_pdf
    return unless resume.attached?

    errors.add(:resume, "must be a PDF") unless resume.content_type == "application/pdf"
    errors.add(:resume, "must be 10 MB or smaller") if resume.byte_size > 10.megabytes
  end
end
