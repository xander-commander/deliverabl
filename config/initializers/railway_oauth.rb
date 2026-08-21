# "Login with Railway" OAuth app config (docs.railway.com/integrations/oauth) — lets a
# customer connect their OWN Railway account/workspace so Deliverabl can provision
# hosting on their behalf, rather than everything running under one Deliverabl-owned
# Render account (see Phase 8 notes in the plan doc). Registered as a self-service
# OAuth app in a Railway workspace's Developer settings — no partner approval needed.
Rails.application.config.x.railway_oauth.client_id = ENV["RAILWAY_OAUTH_CLIENT_ID"].presence || Rails.application.credentials.dig(:railway, :client_id)
Rails.application.config.x.railway_oauth.client_secret = ENV["RAILWAY_OAUTH_CLIENT_SECRET"].presence || Rails.application.credentials.dig(:railway, :client_secret)
Rails.application.config.x.railway_oauth.redirect_uri = ENV["RAILWAY_OAUTH_REDIRECT_URI"].presence || Rails.application.credentials.dig(:railway, :redirect_uri)
