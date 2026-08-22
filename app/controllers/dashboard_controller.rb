class DashboardController < ApplicationController
  before_action :authenticate_user!

  def index
    if current_user.admin?
      redirect_to admin_root_path
      return
    end

    @created_projects = current_user.projects
      .includes(:autonomous_build, github_repository: :github_installation, milestones: :milestone_items)
      .order(updated_at: :desc).to_a
    @project_progress = @created_projects.to_h { |project| [ project.id, project.progress_percentage ] }
    @completed_projects, @active_projects = @created_projects.partition { |project| @project_progress.fetch(project.id) == 100 }
    @project_badges = @created_projects.to_h { |project| [ project.id, action_badge_for(project) ] }
  end

  private

  # What, if anything, still needs the creator's attention on this project —
  # surfaced on the dashboard card so returning after an interruption (payment,
  # GitHub OAuth, a crash mid-build) doesn't mean hunting through every project
  # to find out what's stuck. Mirrors the same state checks the project page's
  # own status partials already use; see AutonomousBuild and _builder_setup.
  def action_badge_for(project)
    return nil unless project.autonomous?

    build = project.autonomous_build
    return { label: "Get started", tone: :info } if build.blank?
    return { label: "Requirements needed", tone: :warning } if build.awaiting_requirements?
    return { label: "Payment needed", tone: :warning } if build.awaiting_payment?
    return { label: "Ready to build", tone: :info } if build.awaiting_continue_to_build?
    return { label: "Building", tone: :info } if build.active?
    return { label: "Needs attention", tone: :danger } if build.blocked?
    return { label: "Build stopped", tone: :danger } if build.failed?

    repository = project.github_repository
    return { label: "Connect GitHub", tone: :warning } if repository.blank? || !repository.github_installation&.active?

    nil
  end
end
