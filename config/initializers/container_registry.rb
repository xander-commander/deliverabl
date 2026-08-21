# The container registry Deliverabl itself owns (NOT a customer's GitHub account) —
# built app images are pushed here from inside the isolated build environment, then
# Render pulls from it. This is what lets deployment avoid requiring every customer
# to separately authorize Render's GitHub App on their own repo. See the plan doc's
# Phase 8 notes for why this design was chosen over Render's native GitHub connect.
Rails.application.config.x.container_registry.host = ENV.fetch("CONTAINER_REGISTRY_HOST", "ghcr.io")
Rails.application.config.x.container_registry.namespace = ENV["CONTAINER_REGISTRY_NAMESPACE"].presence || Rails.application.credentials.dig(:container_registry, :namespace)
Rails.application.config.x.container_registry.username = ENV["CONTAINER_REGISTRY_USERNAME"].presence || Rails.application.credentials.dig(:container_registry, :username)
Rails.application.config.x.container_registry.token = ENV["CONTAINER_REGISTRY_TOKEN"].presence || Rails.application.credentials.dig(:container_registry, :token)
