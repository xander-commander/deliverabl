require "test_helper"

class Ai::ReviewCategoryQualityTest < ActiveSupport::TestCase
  CapturingClient = Struct.new(:payload, :calls) do
    def generate(**arguments)
      self.calls ||= []
      calls << arguments
      Ai::Client::Result.new(data: payload, response_id: "resp_quality")
    end
  end

  test "returns the grader's verdict and includes the page signals in the prompt" do
    client = CapturingClient.new({ "feels_designed" => true, "reasoning" => "on-brand and modern" })

    result = Ai::ReviewCategoryQuality.new(
      project: projects(:public_website), user: users(:one),
      benchmark_summary: "Modern SaaS dashboards use card-based layouts.",
      page_title: "My App", has_favicon: true, page_text: "Welcome", client: client
    ).call

    assert_equal true, result["feels_designed"]
    assert_includes client.calls.first[:input], "card-based layouts"
    assert_includes client.calls.first[:input], "Real favicon present: true"
  end

  test "persists a category_quality_review AiGeneration" do
    client = CapturingClient.new({ "feels_designed" => false, "reasoning" => "generic" })

    assert_difference -> { AiGeneration.category_quality_review.count }, 1 do
      Ai::ReviewCategoryQuality.new(
        project: projects(:public_website), user: users(:one),
        benchmark_summary: "x", page_title: "x", has_favicon: false, page_text: "x", client: client
      ).call
    end
  end
end
