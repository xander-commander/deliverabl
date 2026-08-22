require "test_helper"

class Ai::ScopeChangeRequestTest < ActiveSupport::TestCase
  FakeClient = Struct.new(:payload) do
    def generate(**)
      Ai::Client::Result.new(data: payload, response_id: "resp_test", model: "gpt-4.1", usage: { "input_tokens" => 5_000, "output_tokens" => 500 })
    end
  end

  test "summarizes the request and records AI spend against the autonomous build" do
    project = projects(:public_website)
    project.create_autonomous_build!(state: :ready, spent_cents: 0)
    change_request = project.change_requests.create!(user: project.creator, kind: "fix", description: "The export button does nothing")
    client = FakeClient.new({ "summary" => "Fix the export button so it downloads a CSV.", "item_names" => [ "Wire the export button to the CSV download endpoint" ] })

    result = Ai::ScopeChangeRequest.new(change_request: change_request, client: client).call

    assert_equal "Fix the export button so it downloads a CSV.", result[:summary]
    assert_equal [ "Wire the export button to the CSV download endpoint" ], result[:item_names]
    assert project.autonomous_build.reload.spent_cents.positive?
  end

  test "raises rather than accepting a response that violates the schema's length limits" do
    project = projects(:public_website)
    change_request = project.change_requests.create!(user: project.creator, kind: "fix", description: "Something is broken")
    client = FakeClient.new({ "summary" => "x" * 300, "item_names" => [ "y" * 200 ] })

    assert_raises(Ai::InvalidResponseError) do
      Ai::ScopeChangeRequest.new(change_request: change_request, client: client).call
    end
  end
end
