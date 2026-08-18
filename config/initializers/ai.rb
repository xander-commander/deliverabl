Rails.application.config.x.ai = ActiveSupport::OrderedOptions.new
Rails.application.config.x.ai.model = ENV.fetch("OPENAI_MODEL", "gpt-4.1")
Rails.application.config.x.ai.client_factory = lambda do
  Ai::Client.new(model: Rails.application.config.x.ai.model)
end
Rails.application.config.x.ai.roadmap_model = ENV.fetch("OPENAI_ROADMAP_MODEL", "gpt-5.6-terra")
Rails.application.config.x.ai.roadmap_reasoning_effort = ENV.fetch("OPENAI_ROADMAP_REASONING_EFFORT", "medium")
Rails.application.config.x.ai.roadmap_client_factory = lambda do
  Ai::Client.new(
    model: Rails.application.config.x.ai.roadmap_model,
    reasoning_effort: Rails.application.config.x.ai.roadmap_reasoning_effort
  )
end
Rails.application.config.x.ai.limits = {
  standard: {
    per_day: Rails.env.development? ? 50 : 10,
    per_month: 50
  }
}.freeze

ActiveSupport::Notifications.subscribe("request.ai") do |event|
  payload = event.payload.compact
  Rails.logger.info({ event: "openai.request", **payload }.to_json)
end
