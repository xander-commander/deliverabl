class PagesController < ApplicationController
  def home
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

  def showcase
    @showcase_videos = ShowcaseVideo.published.display_order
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
      deadline: Date.current,
      updated_at: 12.minutes.ago
    )

    discovery = project.milestones.build(name: "Plan", status: :completed, position: 1, completed_at: 1.hour.ago)
    discovery.milestone_items.build(name: "Clarify the app idea", completed: true, position: 1)
    discovery.milestone_items.build(name: "Map the core user experience", completed: true, position: 2)
    discovery.milestone_items.build(name: "Define the project scope and priorities", completed: true, position: 3)
    discovery.milestone_items.build(name: "Confirm the prototype plan", completed: true, position: 4)

    build = project.milestones.build(name: "Build", status: :current, position: 2, due_date: Date.current)
    build.milestone_items.build(name: "Build the core app flow", completed: true, position: 1)
    build.milestone_items.build(name: "Add the key screens and interactions", completed: true, position: 2)
    build.milestone_items.build(name: "Connect the supporting workflows", completed: false, position: 3)
    build.milestone_items.build(name: "Test the complete user journey", completed: false, position: 4)

    launch = project.milestones.build(name: "Delivery", status: :upcoming, position: 3)
    launch.milestone_items.build(name: "Run final quality checks", completed: false, position: 1)
    launch.milestone_items.build(name: "Polish the completed prototype", completed: false, position: 2)
    launch.milestone_items.build(name: "Verify the full app experience", completed: false, position: 3)
    launch.milestone_items.build(name: "Deliver the working prototype", completed: false, position: 4)

    project
  end
end
