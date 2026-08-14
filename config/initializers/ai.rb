Rails.application.config.x.ai = ActiveSupport::OrderedOptions.new
Rails.application.config.x.ai.model = ENV.fetch("OPENAI_MODEL", "gpt-5-mini")
Rails.application.config.x.ai.client_factory = -> { Ai::Client.new }
Rails.application.config.x.ai.limits = {
  standard: {
    per_day: 10,
    per_month: 50
  }
}.freeze
