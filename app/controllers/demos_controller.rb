require "base64"
require "zlib"

class DemosController < ApplicationController
  PERSONAL_PROJECT = {
    "project_name" => "Launch my SaaS",
    "context_name" => "Personal project",
    "owner_name" => "Xander",
    "project_summary" => "A focused first release built around one useful customer workflow.",
    "client_email" => "",
    "source_type" => "organic",
    "role_type" => "developer",
    "deadline" => 30.days.from_now.to_date.iso8601,
    "milestones" => [
      {
        "name" => "Foundation",
        "status" => "completed",
        "completed_date" => 7.days.ago.to_date.iso8601,
        "target_date" => "",
        "items" => [
          { "name" => "Define the product", "completed" => true },
          { "name" => "Create the repository", "completed" => true },
          { "name" => "Set up the database", "completed" => true }
        ]
      },
      {
        "name" => "Build the first release",
        "status" => "current",
        "completed_date" => "",
        "target_date" => 7.days.from_now.to_date.iso8601,
        "items" => [
          { "name" => "Build the core workflow", "completed" => true },
          { "name" => "Test the main user journey", "completed" => false },
          { "name" => "Deploy the application", "completed" => false }
        ]
      },
      {
        "name" => "Launch to customers",
        "status" => "upcoming",
        "completed_date" => "",
        "target_date" => 14.days.from_now.to_date.iso8601,
        "items" => [
          { "name" => "Write the launch page", "completed" => false },
          { "name" => "Invite early customers", "completed" => false },
          { "name" => "Collect launch feedback", "completed" => false }
        ]
      },
      {
        "name" => "Improve and grow",
        "status" => "later",
        "completed_date" => "",
        "target_date" => 30.days.from_now.to_date.iso8601,
        "items" => [
          { "name" => "Review customer feedback", "completed" => false },
          { "name" => "Prioritize improvements", "completed" => false },
          { "name" => "Plan the next release", "completed" => false }
        ]
      }
    ]
  }.freeze

  CLIENT_PROJECT = {
    "project_name" => "Acme website refresh",
    "context_name" => "Client project",
    "owner_name" => "Xander",
    "project_summary" => "A faster, clearer website that turns more visitors into qualified leads.",
    "client_email" => "hello@acmestudio.com",
    "source_type" => "referral",
    "role_type" => "developer",
    "deadline" => 30.days.from_now.to_date.iso8601,
    "milestones" => [
      {
        "name" => "Discovery and direction",
        "status" => "completed",
        "completed_date" => 7.days.ago.to_date.iso8601,
        "target_date" => "",
        "items" => [
          { "name" => "Complete the kickoff", "completed" => true },
          { "name" => "Approve the site map", "completed" => true },
          { "name" => "Approve the visual direction", "completed" => true }
        ]
      },
      {
        "name" => "Design and build",
        "status" => "current",
        "completed_date" => "",
        "target_date" => 7.days.from_now.to_date.iso8601,
        "items" => [
          { "name" => "Design the key pages", "completed" => true },
          { "name" => "Build responsive layouts", "completed" => false },
          { "name" => "Connect the contact form", "completed" => false }
        ]
      },
      {
        "name" => "Client review",
        "status" => "upcoming",
        "completed_date" => "",
        "target_date" => 14.days.from_now.to_date.iso8601,
        "items" => [
          { "name" => "Share the review link", "completed" => false },
          { "name" => "Collect client feedback", "completed" => false },
          { "name" => "Complete final revisions", "completed" => false }
        ]
      },
      {
        "name" => "Launch and handoff",
        "status" => "later",
        "completed_date" => "",
        "target_date" => 30.days.from_now.to_date.iso8601,
        "items" => [
          { "name" => "Run launch checks", "completed" => false },
          { "name" => "Publish the website", "completed" => false },
          { "name" => "Deliver the handoff guide", "completed" => false }
        ]
      }
    ]
  }.freeze

  COOP_PROJECT = CLIENT_PROJECT.deep_merge(
    "project_name" => "Mobile app launch sprint",
    "context_name" => "Northstar product team",
    "owner_name" => "Xander and Maya",
    "project_summary" => "A shared launch plan with clear ownership, handoffs, and visible progress for the whole team.",
    "client_email" => "",
    "milestones" => [
      { "name" => "Launch planning", "status" => "completed", "completed_date" => 7.days.ago.to_date.iso8601, "target_date" => "", "items" => [{ "name" => "Confirm launch scope", "completed" => true }, { "name" => "Assign owners", "completed" => true }] },
      { "name" => "Build and QA", "status" => "current", "completed_date" => "", "target_date" => 7.days.from_now.to_date.iso8601, "items" => [{ "name" => "Complete release candidate", "completed" => true }, { "name" => "Run device QA", "completed" => false }, { "name" => "Prepare release notes", "completed" => false }] },
      { "name" => "Launch day", "status" => "upcoming", "completed_date" => "", "target_date" => 14.days.from_now.to_date.iso8601, "items" => [{ "name" => "Publish the release", "completed" => false }, { "name" => "Watch launch metrics", "completed" => false }] }
    ]
  ).freeze

  before_action :load_demo, only: [ :show, :update, :tracker ]

  def dashboard
    if user_signed_in?
      redirect_to dashboard_path
      return
    end

    User.where(demo_account: true).where("demo_expires_at < ?", Time.current).destroy_all
    demo_user = create_demo_user
    demo_collaborator = create_demo_collaborator(demo_user)
    seed_real_demo_projects(demo_user, demo_collaborator)
    sign_in(demo_user)
    redirect_to dashboard_path, notice: "Welcome to your private demo workspace. Invitations and uploads are disabled."
  end

  def show
    redirect_to demo_dashboard_path
  end

  def update
    redirect_to demo_dashboard_path
  end

  def tracker
    redirect_to demo_dashboard_path
  end

  def destroy_project
    type = normalized_type(params[:type])
    projects = demo_projects
    projects.delete(type)
    write_demo_projects(projects)
    redirect_to demo_dashboard_path, notice: "Demo project deleted. Create another whenever you like."
  end

  private

  def create_demo_user
    token = SecureRandom.hex(6)
    User.create!(
      full_name: "Demo Builder",
      username: "demo_#{token}",
      email: "demo-#{token}@example.test",
      time_zone: "Pacific Time (US & Canada)",
      password: SecureRandom.base64(32),
      terms_accepted: "1",
      demo_account: true,
      demo_expires_at: 4.hours.from_now
    )
  end

  def create_demo_collaborator(owner)
    User.create!(
      full_name: "Maya Chen",
      username: "#{owner.username}_maya",
      email: "maya-#{owner.id}@example.test",
      time_zone: owner.time_zone,
      password: SecureRandom.base64(32),
      terms_accepted: "1",
      demo_account: true,
      demo_expires_at: owner.demo_expires_at
    )
  end

  def seed_real_demo_projects(user, collaborator)
    [ [ PERSONAL_PROJECT, :personal_project ], [ COOP_PROJECT, :coop_project ], [ CLIENT_PROJECT, :client_project ] ].each do |source, kind|
      project = user.projects.create!(
        name: source["project_name"],
        client_name: source["context_name"],
        project_kind: kind,
        role_type: source["role_type"],
        deadline: source["deadline"]
      )
      if kind == :coop_project
        project.project_memberships.create!(user: collaborator, email: collaborator.email, role: :collaborator)
      end
      project.project_notes.create!(user: user, body: "Demo notes are saved here just like they are in a real project.")
      source["milestones"].each_with_index do |milestone_data, index|
        milestone = project.milestones.create!(
          name: milestone_data["name"],
          status: milestone_data["status"] == "later" ? :upcoming : milestone_data["status"],
          due_date: milestone_data["target_date"].presence,
          completed_at: milestone_data["completed_date"].presence,
          position: index + 1
        )
        milestone_actor = kind == :coop_project && index.odd? ? collaborator : user
        milestone_action = milestone.completed? ? "completed" : "created"
        project.record_activity(milestone_actor, milestone_action, "milestone", milestone.name, trackable: milestone, occurred_at: (10 - index).days.ago)
        milestone_data["items"].each_with_index do |item_data, item_index|
          item = milestone.milestone_items.create!(name: item_data["name"], completed: item_data["completed"], position: item_index + 1)
          item_actor = kind == :coop_project && (index + item_index).odd? ? collaborator : user
          item_action = item.completed? ? "completed" : "created"
          project.record_activity(item_actor, item_action, "item", item.name, trackable: item, occurred_at: (9 - index).days.ago + item_index.hours)
        end
      end
      project.record_activity(user, "created", "project", project.name)
    end
  end

  def load_demo
    @demo_type = demo_type
    @demo = params[:new].present? ? default_project.deep_dup : demo_projects.fetch(@demo_type, default_project.deep_dup)
    @progress = progress_percentage(@demo)
  end

  def sanitized_demo
    input = params.require(:demo)
    milestones = input.fetch(:milestones, {}).to_unsafe_h.sort_by { |key, _| key.to_i }.first(8).map do |_, milestone|
      items = milestone.fetch("items", {}).to_h.sort_by { |key, _| key.to_i }.first(8).map do |_, item|
        {
          "name" => clean_text(item["name"], "Untitled item", 100),
          "completed" => ActiveModel::Type::Boolean.new.cast(item["completed"])
        }
      end

      {
        "name" => clean_text(milestone["name"], "Untitled milestone", 100),
        "status" => %w[completed current upcoming later].include?(milestone["status"]) ? milestone["status"] : "upcoming",
        "completed_date" => valid_optional_date(milestone["completed_date"]),
        "target_date" => valid_optional_date(milestone["target_date"]),
        "items" => items
      }
    end

    {
      "project_name" => clean_text(input[:project_name], "Untitled project", 100),
      "context_name" => clean_text(input[:context_name], @demo_type == "client" ? "Client project" : @demo_type == "coop" ? "Co-op project" : "Personal project", 100),
      "owner_name" => clean_text(input[:owner_name], "Builder", 100),
      "project_summary" => clean_text(input[:project_summary], "", 280),
      "client_email" => clean_text(input[:client_email], "", 160),
      "source_type" => %w[organic referral gig_platform existing_client other].include?(input[:source_type]) ? input[:source_type] : "organic",
      "role_type" => %w[developer designer writer strategist other].include?(input[:role_type]) ? input[:role_type] : "other",
      "deadline" => valid_date(input[:deadline]),
      "milestones" => milestones
    }
  end

  def demo_type
    requested_type = params[:type].presence || params.dig(:demo, :project_type)
    normalized_type(requested_type)
  end

  def normalized_type(type)
    %w[client coop personal].include?(type) ? type : "personal"
  end

  def demo_projects
    stored = read_demo_projects
    return stored if stored.present?

    {
      "personal" => PERSONAL_PROJECT.deep_dup,
      "coop" => COOP_PROJECT.deep_dup,
      "client" => CLIENT_PROJECT.deep_dup
    }
  end

  def write_demo_projects(projects)
    json = JSON.generate(projects)
    session[:demo_workspace] = Base64.urlsafe_encode64(Zlib::Deflate.deflate(json))
    session[:demo_workspace_saved_at] = Time.current.to_i
  end

  def read_demo_projects
    return if session[:demo_workspace].blank?
    return clear_expired_demo_workspace if session[:demo_workspace_saved_at].to_i < 12.hours.ago.to_i

    JSON.parse(Zlib::Inflate.inflate(Base64.urlsafe_decode64(session[:demo_workspace])))
  rescue JSON::ParserError, Zlib::Error, ArgumentError
    clear_expired_demo_workspace
  end

  def clear_expired_demo_workspace
    session.delete(:demo_workspace)
    session.delete(:demo_workspace_saved_at)
    nil
  end

  def default_project
    return CLIENT_PROJECT if @demo_type == "client"
    return COOP_PROJECT if @demo_type == "coop"

    PERSONAL_PROJECT
  end

  def clean_text(value, fallback, maximum)
    value.to_s.strip.first(maximum).presence || fallback
  end

  def valid_date(value)
    Date.iso8601(value.to_s).iso8601
  rescue Date::Error
    30.days.from_now.to_date.iso8601
  end

  def valid_optional_date(value)
    return "" if value.blank?

    Date.iso8601(value.to_s).iso8601
  rescue Date::Error
    ""
  end

  def progress_percentage(demo)
    milestones = demo.fetch("milestones", [])
    units = milestones.sum { |milestone| 1 + milestone.fetch("items", []).size }
    return 0 if units.zero?

    completed = milestones.sum do |milestone|
      if milestone["status"] == "completed"
        1 + milestone.fetch("items", []).size
      else
        milestone.fetch("items", []).count { |item| item["completed"] }
      end
    end
    ((completed.to_f / units) * 100).round
  end
end
