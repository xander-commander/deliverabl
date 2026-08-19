Rails.application.config.x.github.app_id = ENV["GITHUB_APP_ID"].presence || Rails.application.credentials.dig(:github, :app_id)
Rails.application.config.x.github.app_slug = ENV["GITHUB_APP_SLUG"].presence || Rails.application.credentials.dig(:github, :app_slug)
Rails.application.config.x.github.client_id = ENV["GITHUB_CLIENT_ID"].presence || Rails.application.credentials.dig(:github, :client_id)
Rails.application.config.x.github.client_secret = ENV["GITHUB_CLIENT_SECRET"].presence || Rails.application.credentials.dig(:github, :client_secret)
github_private_key_path = ENV["GITHUB_PRIVATE_KEY_PATH"].presence
Rails.application.config.x.github.private_key = ENV["GITHUB_PRIVATE_KEY"].presence ||
  (File.read(github_private_key_path) if github_private_key_path && File.file?(github_private_key_path)) ||
  Rails.application.credentials.dig(:github, :private_key)
Rails.application.config.x.github.webhook_secret = ENV["GITHUB_WEBHOOK_SECRET"].presence || Rails.application.credentials.dig(:github, :webhook_secret)
