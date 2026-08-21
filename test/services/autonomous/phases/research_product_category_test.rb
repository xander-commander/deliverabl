require "test_helper"

class Autonomous::Phases::ResearchProductCategoryTest < ActiveSupport::TestCase
  test "persists a BenchmarkBrief from the research result and advances" do
    project = projects(:public_website)
    project.update!(comparable_products: [ "Linear" ])
    build = project.create_autonomous_build!(state: :researching_product_category)
    fake_client = Object.new.tap do |client|
      def client.generate(**)
        Ai::Client::Result.new(
          data: {
            "comparable_products" => [ "Linear" ],
            "functional_patterns" => [ "Fast keyboard nav" ],
            "visual_conventions" => [ "Dense dashboards" ],
            "summary" => "Build it fast and keyboard-first."
          },
          response_id: "resp_1"
        )
      end
    end
    original_factory = Rails.application.config.x.ai.client_factory
    Rails.application.config.x.ai.client_factory = -> { fake_client }

    result = Autonomous::Phases::ResearchProductCategory.new(build).call

    assert_equal :advance, result
    brief = build.reload.benchmark_brief
    assert_equal [ "Linear" ], brief.comparable_product_names
    assert_equal "Build it fast and keyboard-first.", brief.summary_text
  ensure
    Rails.application.config.x.ai.client_factory = original_factory
  end

  test "is a no-op if a benchmark brief already exists" do
    project = projects(:public_website)
    build = project.create_autonomous_build!(state: :researching_product_category)
    build.create_benchmark_brief!(summary_text: "already done")

    result = Autonomous::Phases::ResearchProductCategory.new(build).call

    assert_equal :advance, result
    assert_equal "already done", build.benchmark_brief.summary_text
  end
end
