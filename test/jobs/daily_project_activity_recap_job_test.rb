require "test_helper"

class DailyProjectActivityRecapJobTest < ActiveJob::TestCase
  test "emails one recap to the creator and collaborator and skips demo projects" do
    project = users(:one).projects.create!(name: "Shared launch", client_name: "Launch team", project_kind: :coop_project)
    project.project_memberships.create!(user: users(:two), email: users(:two).email, role: :collaborator)
    project.record_activity(users(:two), "completed", "item", "Run QA")
    project.record_activity(users(:two), "completed", "milestone", "Quality assurance")

    demo = User.create!(
      full_name: "Demo User", username: "recap_demo", email: "recap-demo@example.test",
      password: "password123456789", time_zone: "Pacific Time (US & Canada)", terms_accepted: "1",
      demo_account: true, demo_expires_at: 1.hour.from_now
    )
    demo_project = demo.projects.create!(name: "Demo client", client_name: "Demo", project_kind: :client_project, client_email: "demo-client@example.test")
    demo_project.record_activity(demo, "updated", "project settings", demo_project.name)

    assert_difference(-> { ActionMailer::Base.deliveries.size }, 2) do
      DailyProjectActivityRecapJob.perform_now(since: 1.hour.ago)
    end
    assert_equal [ users(:one).email, users(:two).email ].sort, ActionMailer::Base.deliveries.last(2).flat_map(&:to).sort
  end
end
