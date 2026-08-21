# Config for the Render deployment provider (app/services/hosting/providers/render.rb).
# Deliberately separate from config.x.coding/config.x.ai so the deployment provider
# can change independently of the coding-agent/planning integrations.
#
# default_plan/default_db_plan are supervised-rollout test defaults, not a
# permanent product decision about who pays for customer hosting — see the plan
# doc's Phase 8 notes. Nothing in Hosting::Provider or Autonomous:: hardcodes
# these values; they only ever read them from here.
Rails.application.config.x.render.api_key = ENV["RENDER_API_KEY"].presence || Rails.application.credentials.dig(:render, :api_key)
Rails.application.config.x.render.owner_id = ENV["RENDER_OWNER_ID"].presence || Rails.application.credentials.dig(:render, :owner_id)
Rails.application.config.x.render.registry_credential_id = ENV["RENDER_REGISTRY_CREDENTIAL_ID"].presence || Rails.application.credentials.dig(:render, :registry_credential_id)
Rails.application.config.x.render.default_plan = ENV.fetch("RENDER_DEFAULT_PLAN", "free")
Rails.application.config.x.render.default_db_plan = ENV.fetch("RENDER_DEFAULT_DB_PLAN", "free")
Rails.application.config.x.render.default_region = ENV.fetch("RENDER_DEFAULT_REGION", "oregon")
Rails.application.config.x.render.provider_factory = lambda do
  Hosting::Providers::Render.new
end
