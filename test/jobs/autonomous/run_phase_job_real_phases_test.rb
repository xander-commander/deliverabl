require "test_helper"

class Autonomous::RunPhaseJobRealPhasesTest < ActiveJob::TestCase
  test "the real chain runs preparing through research, then pauses waiting on requirements" do
    project = projects(:public_website)
    fake_client = Object.new.tap do |client|
      def client.generate(**)
        Ai::Client::Result.new(
          data: {
            "comparable_products" => [ "Example Co" ],
            "functional_patterns" => [],
            "visual_conventions" => [],
            "summary" => "Keep it simple."
          },
          response_id: "resp_chain"
        )
      end
    end
    original_factory = Rails.application.config.x.ai.client_factory
    Rails.application.config.x.ai.client_factory = -> { fake_client }
    build = project.create_autonomous_build!(state: :preparing, phase_updated_at: Time.current)

    perform_enqueued_jobs do
      Autonomous::RunPhaseJob.perform_later(build.id)
    end

    build.reload
    assert build.generating_requirements?
    assert build.awaiting_requirements?
    assert project.project_secrets.exists?(kind: ProjectSecret::RAILS_MASTER_KEY)
    assert build.benchmark_brief.present?
  ensure
    Rails.application.config.x.ai.client_factory = original_factory
  end
end
