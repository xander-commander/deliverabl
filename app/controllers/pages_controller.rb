class PagesController < ApplicationController
  def home
    @project = landing_preview_project
    @project.name = "your app"
    @project.milestones[0].name = "Plan"
    @project.milestones[1].name = "Build"
    @project.milestones[2].name = "Delivery"
  end

  def showcase
    @showcase_videos = ShowcaseVideo.published.display_order
  end

  def privacy
  end

  def terms
  end

  private

  def landing_preview_project
    creator = User.new(full_name: "Xander", username: "xander", email: "team@deliverabl.io")
    project = Project.new(
      name: "deliverabl.io",
      client_name: "Acme Studio",
      creator: creator,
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
