require "test_helper"

class Ai::ResearchBenchmarkBriefTest < ActiveSupport::TestCase
  CapturingClient = Struct.new(:payload, :calls) do
    def generate(**arguments)
      self.calls ||= []
      calls << arguments
      Ai::Client::Result.new(data: payload, response_id: "resp_benchmark")
    end
  end

  test "includes the user-named comparable in the request without treating it as the only reference" do
    payload = {
      "comparable_products" => [ "Linear", "Height", "Shortcut" ],
      "functional_patterns" => [ "Keyboard-first navigation" ],
      "visual_conventions" => [ "Dense, high-contrast dashboards" ],
      "summary" => "Build a fast, keyboard-friendly issue tracker."
    }
    client = CapturingClient.new(payload)

    result = Ai::ResearchBenchmarkBrief.new(
      project: projects(:public_website),
      user: users(:one),
      user_provided_comparables: [ "Linear" ],
      client: client
    ).call

    assert_includes client.calls.first[:input], "Linear"
    assert_equal [ "Linear", "Height", "Shortcut" ], result[:comparable_products]
    assert_equal [ "Linear" ], result[:user_provided_comparables]
    assert result[:generation_id].present?
  end

  test "still researches the category when the user provides no comparable" do
    payload = {
      "comparable_products" => [ "Notion", "Coda" ],
      "functional_patterns" => [],
      "visual_conventions" => [],
      "summary" => "General workspace conventions."
    }
    client = CapturingClient.new(payload)

    result = Ai::ResearchBenchmarkBrief.new(project: projects(:public_website), user: users(:one), client: client).call

    assert_includes client.calls.first[:input], "did not name a comparable product"
    assert_equal [], result[:user_provided_comparables]
    assert_equal [ "Notion", "Coda" ], result[:comparable_products]
  end

  test "persists a benchmark_research AiGeneration" do
    payload = { "comparable_products" => [ "X" ], "functional_patterns" => [], "visual_conventions" => [], "summary" => "s" }
    client = CapturingClient.new(payload)

    assert_difference -> { AiGeneration.benchmark_research.count }, 1 do
      Ai::ResearchBenchmarkBrief.new(project: projects(:public_website), user: users(:one), client: client).call
    end
  end
end
