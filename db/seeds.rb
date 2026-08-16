# This file should ensure the existence of records required to run the application in every environment (production,
# development, test). The code here should be idempotent so that it can be executed at any point in every environment.
# The data can then be loaded with the bin/rails db:seed command (or created alongside the database with db:setup).
#
if Rails.env.development?
  admin = User.find_or_initialize_by(email: "admin@example.com")
  admin.assign_attributes(
    full_name: "Admin",
    username: "deliverabl_admin",
    time_zone: "Pacific Time (US & Canada)",
    role: :admin,
    password: "password",
    password_confirmation: "password",
    terms_accepted: "1"
  ) if admin.new_record?
  admin.save!
end

if (admin = User.admin.order(:created_at).first)
  [
    [ "founder-analytics-dashboard", "Analytics prototype", "Smart prototypes", [ "Prove the core workflow", "Build the clickable prototype", "Test with users" ] ],
    [ "customer-onboarding-portal", "API-powered customer portal", "API-powered MVPs", [ "Define the API workflow", "Connect the customer workspace", "Test the handoff" ] ],
    [ "subscription-product-prototype", "Focused SaaS prototype", "Small SaaS tools", [ "Shape the core experience", "Build the useful version", "Run user review" ] ],
    [ "operations-automation-workspace", "Operations workflow automation", "Automations", [ "Document the manual process", "Automate the workflow", "Review the prototype" ] ]
  ].each do |slug, name, client_name, milestone_names|
    project = admin.projects.find_or_initialize_by(slug: slug)
    project.assign_attributes(
      name: name,
      client_name: client_name,
      project_kind: :client_project,
      role_type: :developer,
      deadline: 30.days.from_now.to_date,
      featured_on_hire: true
    )
    project.save!
    next if project.milestones.exists?

    milestone_names.each_with_index do |milestone_name, index|
      milestone = project.milestones.create!(name: milestone_name, position: index + 1, status: index.zero? ? :completed : index == 1 ? :current : :upcoming, completed_at: (5.days.ago if index.zero?))
      milestone.milestone_items.create!(name: "Review #{milestone_name.downcase}", position: 1, completed: index.zero?)
      milestone.milestone_items.create!(name: "Approve #{milestone_name.downcase}", position: 2, completed: index.zero?)
    end
  end
end
