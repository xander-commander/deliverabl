require "test_helper"

class Secrets::ProjectSampleAccountTest < ActiveSupport::TestCase
  test "creates a sample-account secret the first time and returns fixed email plus a generated password" do
    project = projects(:public_website)

    credentials = Secrets::ProjectSampleAccount.fetch_or_create!(project)

    assert_equal Secrets::ProjectSampleAccount::EMAIL, credentials.email
    assert_equal 20, credentials.password.length
    assert project.project_secrets.exists?(kind: ProjectSecret::SAMPLE_ACCOUNT_PASSWORD)
  end

  test "is idempotent — returns the same password on repeated calls instead of rotating it" do
    project = projects(:public_website)

    first = Secrets::ProjectSampleAccount.fetch_or_create!(project)
    second = Secrets::ProjectSampleAccount.fetch_or_create!(project)

    assert_equal first.password, second.password
    assert_equal 1, project.project_secrets.where(kind: ProjectSecret::SAMPLE_ACCOUNT_PASSWORD).count
  end

  test "stores the password encrypted, never as plaintext" do
    project = projects(:public_website)

    credentials = Secrets::ProjectSampleAccount.fetch_or_create!(project)
    secret = project.project_secrets.find_by!(kind: ProjectSecret::SAMPLE_ACCOUNT_PASSWORD)

    raw_value = ActiveRecord::Base.connection.select_value("SELECT value FROM project_secrets WHERE id = #{secret.id}")
    assert_not_equal credentials.password, raw_value
  end

  test "each project gets its own isolated password" do
    project_a = projects(:public_website)
    project_b = Project.create!(creator: users(:one), name: "Isolated sample #{SecureRandom.hex(4)}", client_name: "Demo", project_kind: :personal_project)

    credentials_a = Secrets::ProjectSampleAccount.fetch_or_create!(project_a)
    credentials_b = Secrets::ProjectSampleAccount.fetch_or_create!(project_b)

    assert_not_equal credentials_a.password, credentials_b.password
  end
end
