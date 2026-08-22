# Config for the autonomous build pipeline's coding-agent integration.
# Deliberately separate from config.x.ai (OpenAI planning) and config.x.github so the
# coding-agent provider and the starter-template source can change independently.
Rails.application.config.x.coding.starter_template_repo =
  ENV["RAILS_STARTER_TEMPLATE_REPO"].presence ||
  Rails.application.credentials.dig(:coding, :starter_template_repo) ||
  "https://github.com/deliverabl/deliverabl_starter_rails_project.git"

Rails.application.config.x.coding.anthropic_model = ENV.fetch("ANTHROPIC_CODING_MODEL", "claude-sonnet-5")
Rails.application.config.x.coding.anthropic_reasoning_effort = ENV.fetch("ANTHROPIC_CODING_REASONING_EFFORT", "medium")
Rails.application.config.x.coding.anthropic_api_key = ENV["ANTHROPIC_API_KEY"].presence || Rails.application.credentials.dig(:coding, :anthropic_api_key)
Rails.application.config.x.coding.client_factory = lambda do
  Coding::ClaudeClient.new(model: Rails.application.config.x.coding.anthropic_model)
end
