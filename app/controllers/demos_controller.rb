class DemosController < ApplicationController
  DEFAULT_PROJECT = {
    "project_name" => "Launch my SaaS",
    "context_name" => "Personal project",
    "owner_name" => "Xander",
    "deadline" => 30.days.from_now.to_date.iso8601,
    "milestones" => [
      {
        "name" => "Foundation",
        "status" => "completed",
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
        "goal" => "Ship the smallest useful version.",
        "items" => [
          { "name" => "Build the core workflow", "completed" => true },
          { "name" => "Test the main user journey", "completed" => false },
          { "name" => "Deploy the application", "completed" => false }
        ]
      }
    ]
  }.freeze

  before_action :load_demo

  def show
  end

  def update
    session[:demo_project] = sanitized_demo
    redirect_to tracker_demo_path, notice: "Your demo tracker is ready."
  end

  def tracker
  end

  private

  def load_demo
    @demo = session[:demo_project].presence || DEFAULT_PROJECT.deep_dup
    @progress = progress_percentage(@demo)
  end

  def sanitized_demo
    input = params.require(:demo)
    milestones = input.fetch(:milestones, {}).to_unsafe_h.sort_by { |key, _| key.to_i }.first(2).map do |_, milestone|
      items = milestone.fetch("items", {}).to_h.sort_by { |key, _| key.to_i }.first(3).map do |_, item|
        {
          "name" => clean_text(item["name"], "Untitled item", 100),
          "completed" => ActiveModel::Type::Boolean.new.cast(item["completed"])
        }
      end

      {
        "name" => clean_text(milestone["name"], "Untitled milestone", 100),
        "status" => %w[completed current upcoming].include?(milestone["status"]) ? milestone["status"] : "upcoming",
        "goal" => clean_text(milestone["goal"], "", 240),
        "items" => items
      }
    end

    {
      "project_name" => clean_text(input[:project_name], "Untitled project", 100),
      "context_name" => clean_text(input[:context_name], "Personal project", 100),
      "owner_name" => clean_text(input[:owner_name], "Builder", 100),
      "deadline" => valid_date(input[:deadline]),
      "milestones" => milestones
    }
  end

  def clean_text(value, fallback, maximum)
    value.to_s.strip.first(maximum).presence || fallback
  end

  def valid_date(value)
    Date.iso8601(value.to_s).iso8601
  rescue Date::Error
    30.days.from_now.to_date.iso8601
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
