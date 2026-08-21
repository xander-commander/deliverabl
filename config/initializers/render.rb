# Config for the Render deployment provider (app/services/hosting/providers/render.rb).
# No longer the default provider — Autonomous::Deploy defaults to Railway, using
# the project creator's own connected account (see Autonomous::Deploy.default_provider_for
# and config/initializers/railway_oauth.rb) — but the class and this config are kept
# as a working alternative Hosting::Provider implementation, not deleted.
Rails.application.config.x.render.api_key = ENV["RENDER_API_KEY"].presence || Rails.application.credentials.dig(:render, :api_key)
Rails.application.config.x.render.owner_id = ENV["RENDER_OWNER_ID"].presence || Rails.application.credentials.dig(:render, :owner_id)
Rails.application.config.x.render.registry_credential_id = ENV["RENDER_REGISTRY_CREDENTIAL_ID"].presence || Rails.application.credentials.dig(:render, :registry_credential_id)
Rails.application.config.x.render.default_plan = ENV.fetch("RENDER_DEFAULT_PLAN", "free")
Rails.application.config.x.render.default_db_plan = ENV.fetch("RENDER_DEFAULT_DB_PLAN", "free")
Rails.application.config.x.render.default_region = ENV.fetch("RENDER_DEFAULT_REGION", "oregon")
