require "test_helper"

class Autonomous::Phases::GenerateRequirementsTest < ActiveSupport::TestCase
  test "pauses when the project has no finalized requirements yet" do
    project = projects(:public_website)
    build = project.create_autonomous_build!(state: :generating_requirements)

    assert_equal :pause, Autonomous::Phases::GenerateRequirements.new(build).call
  end

  test "advances once a requirements document is persisted" do
    project = projects(:public_website)
    build = project.create_autonomous_build!(state: :generating_requirements)
    project.resources.attach(io: StringIO.new("# Requirements"), filename: "reqs.md", content_type: "text/markdown")
    project.resources.attachments.last.update!(resource_type: "requirements")

    assert_equal :advance, Autonomous::Phases::GenerateRequirements.new(build).call
  end
end
