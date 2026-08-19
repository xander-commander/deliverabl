class PagesController < ApplicationController
  def home
    @project = landing_preview_project
  end

  def builder_preview
    @project = landing_preview_project
    @project.name = "your app"
    @project.milestones[0].name = "Plan"
    @project.milestones[1].name = "Build"
    @project.milestones[2].name = "Delivery"
  end

  def hire
    @featured_projects = Project.where(featured_on_hire: true, creator: User.admin)
      .includes(:creator, milestones: :milestone_items).order(updated_at: :desc).limit(4)
    @hire_inquiry = HireInquiry.new
  end

  def hire_project
    @project = Project.where(featured_on_hire: true, creator: User.admin)
      .with_attached_resources.includes(:creator, { project_activities: :user }, milestones: [ :milestone_items, { screenshots_attachments: :blob } ]).find(params[:id])
  end

  def privacy
  end

  def terms
  end

  def portfolio
    @portfolio_user = User.find_by!("lower(username) = ?", params[:username].to_s.downcase)
    if @portfolio_user.profile_private? && current_user != @portfolio_user
      render_not_found
      return
    end
    @projects = @portfolio_user.projects.where(show_on_portfolio: true)
      .with_attached_resources
      .includes(:creator, { project_memberships: :user }, { project_activities: :user }, milestones: [ :milestone_items, { screenshots_attachments: :blob } ])
      .order(updated_at: :desc)
      .select(&:complete?)
  end

  private

  def landing_preview_project
    creator = User.new(full_name: "Xander", username: "xander", email: "team@deliverabl.io")
    project = Project.new(
      name: "deliverabl.io",
      client_name: "Acme Studio",
      creator: creator,
      project_kind: :client_project,
      deadline: Date.new(2026, 9, 18),
      updated_at: 12.minutes.ago
    )

    discovery = project.milestones.build(name: "Discovery", status: :completed, position: 1, completed_at: 1.week.ago)
    discovery.milestone_items.build(name: "Approve creative direction", completed: true, position: 1)
    discovery.milestone_items.build(name: "Confirm site map", completed: true, position: 2)

    build = project.milestones.build(name: "Build", status: :current, position: 2, due_date: Date.new(2026, 9, 18))
    build.milestone_items.build(name: "Core workflow", completed: true, position: 1)
    build.milestone_items.build(name: "Client tracker", completed: false, position: 2)

    launch = project.milestones.build(name: "Launch", status: :upcoming, position: 3)
    launch.milestone_items.build(name: "Production review", completed: false, position: 1)

    project
  end
end
