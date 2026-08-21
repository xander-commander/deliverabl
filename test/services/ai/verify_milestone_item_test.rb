require "test_helper"

class Ai::VerifyMilestoneItemTest < ActiveSupport::TestCase
  CapturingClient = Struct.new(:payload, :calls) do
    def generate(**arguments)
      self.calls ||= []
      calls << arguments
      Ai::Client::Result.new(data: payload, response_id: "resp_verify")
    end
  end

  test "returns satisfied/not results keyed to the real milestone item ids" do
    milestone = milestones(:authentication)
    item = milestone_items(:login)
    payload = { "results" => [ { "item_id" => item.id.to_s, "satisfied" => true, "reasoning" => "Login flow is implemented in sessions_controller.rb." } ] }
    client = CapturingClient.new(payload)

    result = Ai::VerifyMilestoneItem.new(
      project: projects(:public_website), user: users(:one), milestone: milestone,
      items: [ item ], file_contents: { "app/controllers/sessions_controller.rb" => "class SessionsController; end" }, client: client
    ).call

    assert_equal [ { "item_id" => item.id.to_s, "satisfied" => true, "reasoning" => "Login flow is implemented in sessions_controller.rb." } ], result["results"]
    assert_includes client.calls.first[:input], "sessions_controller.rb"
  end

  test "drops results for item ids that were not actually supplied" do
    milestone = milestones(:authentication)
    item = milestone_items(:login)
    payload = { "results" => [ { "item_id" => "999999", "satisfied" => true, "reasoning" => "hallucinated" } ] }
    client = CapturingClient.new(payload)

    result = Ai::VerifyMilestoneItem.new(
      project: projects(:public_website), user: users(:one), milestone: milestone,
      items: [ item ], file_contents: {}, client: client
    ).call

    assert_empty result["results"]
  end

  test "persists a milestone_verification AiGeneration" do
    milestone = milestones(:authentication)
    item = milestone_items(:login)
    client = CapturingClient.new({ "results" => [] })

    assert_difference -> { AiGeneration.milestone_verification.count }, 1 do
      Ai::VerifyMilestoneItem.new(
        project: projects(:public_website), user: users(:one), milestone: milestone,
        items: [ item ], file_contents: {}, client: client
      ).call
    end
  end
end
