require "test_helper"

class Ai::VerifyRequirementsCoverageTest < ActiveSupport::TestCase
  CapturingClient = Struct.new(:payload, :calls) do
    def generate(**arguments)
      self.calls ||= []
      calls << arguments
      Ai::Client::Result.new(data: payload, response_id: "resp_coverage")
    end
  end

  test "returns normalized results and includes the routes/file evidence in the prompt" do
    payload = { "results" => [ { "capability" => "sign in", "satisfied" => true, "reasoning" => "session resource exists" } ] }
    client = CapturingClient.new(payload)

    result = Ai::VerifyRequirementsCoverage.new(
      project: projects(:public_website), user: users(:one),
      requirements_text: "Users can sign in", routes_text: "resource :session", file_listing: "app/models/session.rb",
      client: client
    ).call

    assert_equal [ { "capability" => "sign in", "satisfied" => true, "reasoning" => "session resource exists" } ], result["results"]
    assert_includes client.calls.first[:input], "resource :session"
  end

  test "drops malformed results missing a capability" do
    payload = { "results" => [ { "capability" => "", "satisfied" => true, "reasoning" => "x" } ] }
    client = CapturingClient.new(payload)

    result = Ai::VerifyRequirementsCoverage.new(
      project: projects(:public_website), user: users(:one),
      requirements_text: "x", routes_text: "x", file_listing: "x", client: client
    ).call

    assert_empty result["results"]
  end

  test "persists a requirements_coverage_review AiGeneration" do
    client = CapturingClient.new({ "results" => [] })

    assert_difference -> { AiGeneration.requirements_coverage_review.count }, 1 do
      Ai::VerifyRequirementsCoverage.new(
        project: projects(:public_website), user: users(:one),
        requirements_text: "x", routes_text: "x", file_listing: "x", client: client
      ).call
    end
  end
end
