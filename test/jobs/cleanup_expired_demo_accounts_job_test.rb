require "test_helper"

class CleanupExpiredDemoAccountsJobTest < ActiveJob::TestCase
  test "deletes expired demo users and their projects" do
    user = User.create!(
      full_name: "Expired Demo",
      username: "expired_demo",
      email: "expired-demo@example.test",
      password: "password123456789",
      time_zone: "Pacific Time (US & Canada)",
      terms_accepted: "1",
      demo_account: true,
      demo_expires_at: 1.minute.ago
    )
    user.projects.create!(name: "Temporary project", project_kind: :personal_project)

    assert_difference("User.count", -1) do
      assert_difference("Project.count", -1) { CleanupExpiredDemoAccountsJob.perform_now }
    end
  end

  test "deletes legacy demo users without an expiration" do
    user = User.create!(
      full_name: "Legacy Demo", username: "legacy_demo", email: "legacy-demo@example.test",
      password: "password123456789", time_zone: "Pacific Time (US & Canada)",
      terms_accepted: "1", demo_account: true, demo_expires_at: nil
    )

    assert_difference("User.count", -1) { CleanupExpiredDemoAccountsJob.perform_now }
    assert_not User.exists?(user.id)
  end
end
