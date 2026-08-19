require "test_helper"

class DailyProjectActivityRecapJobTest < ActiveJob::TestCase
  test "emails one recap to the creator and collaborator" do
    project = users(:one).projects.create!(name: "Shared launch", client_name: "Launch team", project_kind: :coop_project)
    project.project_memberships.create!(user: users(:two), email: users(:two).email, role: :collaborator)
    project.record_activity(users(:two), "completed", "item", "Run QA")
    project.record_activity(users(:two), "completed", "milestone", "Quality assurance")

    assert_difference(-> { ActionMailer::Base.deliveries.size }, 2) do
      DailyProjectActivityRecapJob.perform_now(since: 1.hour.ago)
    end
    assert_equal [ users(:one).email, users(:two).email ].sort, ActionMailer::Base.deliveries.last(2).flat_map(&:to).sort
  end
end
