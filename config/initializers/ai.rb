Rails.application.config.x.ai = ActiveSupport::OrderedOptions.new
Rails.application.config.x.ai.model = ENV.fetch("OPENAI_MODEL", "gpt-5-mini")
Rails.application.config.x.ai.project_plan_model = ENV.fetch("OPENAI_PROJECT_PLAN_MODEL", "gpt-4.1-mini")
Rails.application.config.x.ai.model_for = lambda do |feature|
  project_planning_features = %i[project_plan milestone_proposal additional_milestone requirements_generation]
  feature.in?(project_planning_features) ? Rails.application.config.x.ai.project_plan_model : Rails.application.config.x.ai.model
end
Rails.application.config.x.ai.client_factory = lambda do |feature: nil|
  Ai::Client.new(model: Rails.application.config.x.ai.model_for.call(feature))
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
