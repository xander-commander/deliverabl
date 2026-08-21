require "test_helper"

class Autonomous::Phases::PreparingSampleExperienceTest < ActiveSupport::TestCase
  test "reserves sample-account credentials and records sample_account_created_at, then advances" do
    project = projects(:public_website)
    build = project.create_autonomous_build!(state: :preparing_sample_experience)

    result = Autonomous::Phases::PreparingSampleExperience.new(build).call

    assert_equal :advance, result
    assert project.project_secrets.exists?(kind: ProjectSecret::SAMPLE_ACCOUNT_PASSWORD)
    assert build.reload.sample_account_created_at.present?
  end

  test "is idempotent — does not rotate the password or clobber an already-recorded timestamp" do
    project = projects(:public_website)
    build = project.create_autonomous_build!(state: :preparing_sample_experience)
    Autonomous::Phases::PreparingSampleExperience.new(build).call
    build.reload
    original_password = project.project_secrets.find_by!(kind: ProjectSecret::SAMPLE_ACCOUNT_PASSWORD).value
    original_timestamp = build.sample_account_created_at

    Autonomous::Phases::PreparingSampleExperience.new(build).call

    assert_equal original_password, project.project_secrets.find_by!(kind: ProjectSecret::SAMPLE_ACCOUNT_PASSWORD).value
    assert_equal original_timestamp, build.reload.sample_account_created_at
  end
end
