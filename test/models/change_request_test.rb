require "test_helper"

class ChangeRequestTest < ActiveSupport::TestCase
  test "requires a description" do
    change_request = ChangeRequest.new(project: projects(:public_website), user: users(:one), kind: :fix)

    assert_not change_request.valid?
    assert_includes change_request.errors[:description], "can't be blank"
  end

  test "rejects unsupported attachment types" do
    change_request = projects(:public_website).change_requests.build(user: users(:one), kind: :fix, description: "Fix the header")
    change_request.resources.attach(io: StringIO.new("not really a video"), filename: "clip.mp4", content_type: "video/mp4")

    assert_not change_request.valid?
    assert_includes change_request.errors[:resources], "must be an image, PDF, or CSV file"
  end

  test "each kind asks its own set of questions" do
    assert_equal [ :description, :desired_outcome ], ChangeRequest::QUESTIONS_BY_KIND["fix"].keys
    assert_equal [ :description, :desired_outcome, :inspiration_reference ], ChangeRequest::QUESTIONS_BY_KIND["feature"].keys
    assert_equal [ :description, :inspiration_reference ], ChangeRequest::QUESTIONS_BY_KIND["design"].keys
    assert_equal [ :description, :desired_outcome ], ChangeRequest::QUESTIONS_BY_KIND["test"].keys
  end

  test "test is a valid kind, matching the four categories advertised on the marketing page" do
    change_request = projects(:public_website).change_requests.build(user: users(:one), kind: :test, description: "Check that checkout works")

    assert change_request.valid?
    assert_equal %w[fix test feature design], ChangeRequest.kinds.keys
  end

  test "notes can be attached to a change request" do
    project = projects(:public_website)
    note = project.project_notes.create!(user: users(:one), body: "Users keep missing the export button")
    change_request = project.change_requests.create!(user: users(:one), kind: :fix, description: "Fix the export flow")

    change_request.project_notes = [ note ]

    assert_equal [ note ], change_request.reload.project_notes
  end

  test "scoped is a valid status, distinct from submitted and in_progress" do
    change_request = projects(:public_website).change_requests.create!(user: users(:one), kind: :fix, description: "Fix the header")

    change_request.update!(status: :scoped, scope_summary: "Fix the header alignment.", scoped_item_names: [ "Realign the header logo" ], scoped_at: Time.current)

    assert change_request.scoped?
    assert_equal %w[submitted in_progress completed scoped], ChangeRequest.statuses.keys
  end

  test "has_one milestone associates the milestone created for its approved Step" do
    project = projects(:public_website)
    change_request = project.change_requests.create!(user: users(:one), kind: :fix, description: "Fix the header")
    milestone = project.milestones.create!(name: "Fix the header", position: 1, change_request: change_request)

    assert_equal milestone, change_request.reload.milestone
  end
end
