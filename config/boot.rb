ENV["BUNDLE_GEMFILE"] ||= File.expand_path("../Gemfile", __dir__)

require "bundler/setup" # Set up gems listed in the Gemfile.
require "bootsnap/setup" # Speed up boot time by caching expensive operations.

unless ENV.fetch("RAILS_ENV", "development") == "production"
  require "dotenv"
  Dotenv.load(File.expand_path("../.env.local", __dir__), File.expand_path("../.env.builder.local", __dir__))
end
