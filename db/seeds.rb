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
