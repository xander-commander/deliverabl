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
        "goal" => "Turn the idea into a working foundation.",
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
        "goal" => "Ship the smallest useful version.",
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
        "goal" => "Put the first release in front of real customers.",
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
        "goal" => "Use customer feedback to decide what comes next.",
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
        "goal" => "Agree on the audience, goals, and creative direction.",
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
        "goal" => "Turn the approved direction into a working website.",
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
        "goal" => "Review the complete site and gather final feedback.",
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
        "goal" => "Publish the site and hand everything over cleanly.",
        "items" => [
          { "name" => "Run launch checks", "completed" => false },
          { "name" => "Publish the website", "completed" => false },
          { "name" => "Deliver the handoff guide", "completed" => false }
        ]
      }
    ]
  }.freeze

  before_action :load_demo

  def show
  end

  def update
    session[:demo_project] = sanitized_demo
    session[:demo_project_type] = @demo_type
    redirect_to tracker_demo_path(type: @demo_type), notice: "Your demo tracker is ready."
  end

  def tracker
  end

  private

  def load_demo
    @demo_type = demo_type
    @demo = if session[:demo_project_type] == @demo_type
      session[:demo_project].presence || default_project.deep_dup
    else
      default_project.deep_dup
    end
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
        "goal" => clean_text(milestone["goal"], "", 240),
        "items" => items
      }
    end

    {
      "project_name" => clean_text(input[:project_name], "Untitled project", 100),
      "context_name" => clean_text(input[:context_name], @demo_type == "client" ? "Client project" : "Personal project", 100),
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
    requested_type == "client" ? "client" : "personal"
  end

  def default_project
    @demo_type == "client" ? CLIENT_PROJECT : PERSONAL_PROJECT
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
