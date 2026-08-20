require "test_helper"

class Autonomous::Phases::PreparingTest < ActiveSupport::TestCase
  test "provisions the project's master key and advances" do
    project = projects(:public_website)
    build = project.create_autonomous_build!(state: :preparing)

    result = Autonomous::Phases::Preparing.new(build).call

    assert_equal :advance, result
    assert project.project_secrets.exists?(kind: ProjectSecret::RAILS_MASTER_KEY)
  end

  test "does not provision a second master key if one already exists" do
    project = projects(:public_website)
    build = project.create_autonomous_build!(state: :preparing)
    existing_key = Secrets::ProjectMasterKey.fetch_or_create!(project)

    Autonomous::Phases::Preparing.new(build).call

    assert_equal 1, project.project_secrets.where(kind: ProjectSecret::RAILS_MASTER_KEY).count
    assert_equal existing_key, project.project_secrets.find_by(kind: ProjectSecret::RAILS_MASTER_KEY).value
  end
end
