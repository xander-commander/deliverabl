require "json"
require "net/http"

module Render
  # Raw HTTP client for the Render REST API (api-docs.render.com) — same house
  # style as Github::Client: no SDK gem, explicit Net::HTTP, one Error hierarchy.
  # Request/response shapes here are built from Render's published API reference,
  # not yet exercised against the live API (no Render account/key provisioned in
  # this environment yet) — correct-per-documentation but unverified, exactly the
  # same state Coding::Environments::Codespace was in before Phase 3/4 shipped.
  class Client
    API_URL = "https://api.render.com/v1"

    class Error < StandardError; end
    class ConfigurationError < Error; end
    class Unauthorized < Error; end
    class NotFound < Error; end

    def initialize(config: Rails.application.config.x.render)
      @config = config
    end

    def configured?
      config.api_key.present? && config.owner_id.present?
    end

    def create_postgres(name:, plan:, region:)
      request(:post, "/postgres", body: {
        name: name, ownerId: config.owner_id, plan: plan, region: region, version: "16"
      })
    end

    def postgres_connection_info(postgres_id)
      request(:get, "/postgres/#{escape_path(postgres_id)}/connection-info")
    end

    def create_image_service(name:, image_path:, env_vars:, plan:, region:, pre_deploy_command: nil)
      request(:post, "/services", body: {
        type: "web_service",
        name: name,
        ownerId: config.owner_id,
        image: { imagePath: image_path, ownerId: config.owner_id, registryCredentialId: config.registry_credential_id }.compact,
        envVars: env_vars.map { |key, value| { key: key, value: value } },
        serviceDetails: {
          runtime: "image", env: "image", plan: plan, region: region,
          preDeployCommand: pre_deploy_command
        }.compact
      })
    end

    def update_env_vars(service_id, env_vars:)
      request(:put, "/services/#{escape_path(service_id)}/env-vars", body:
        env_vars.map { |key, value| { key: key, value: value } })
    end

    def create_deploy(service_id, image_url:)
      request(:post, "/services/#{escape_path(service_id)}/deploys", body: { imageUrl: image_url })
    end

    def service(service_id)
      request(:get, "/services/#{escape_path(service_id)}")
    end

    def delete_service(service_id)
      request(:delete, "/services/#{escape_path(service_id)}")
    end

    def delete_postgres(postgres_id)
      request(:delete, "/postgres/#{escape_path(postgres_id)}")
    end

    private

    attr_reader :config

    def ensure_configured!
      raise ConfigurationError, "Render is not configured (missing API key/owner id)." unless configured?
    end

    def request(method, path, body: nil)
      ensure_configured!
      uri = URI.join("#{API_URL}/", path.delete_prefix("/"))
      req = Net::HTTP.const_get(method.to_s.capitalize).new(uri)
      req["Accept"] = "application/json"
      req["Authorization"] = "Bearer #{config.api_key}"
      if body
        req["Content-Type"] = "application/json"
        req.body = JSON.generate(body)
      end
      response = Net::HTTP.start(uri.hostname, uri.port, use_ssl: true, open_timeout: 5, read_timeout: 30) { |http| http.request(req) }
      parse_response(response)
    rescue SocketError, Timeout::Error, Errno::ECONNREFUSED
      raise Error, "Render is unavailable right now. Please try again."
    end

    def parse_response(response)
      body = response.body.present? ? JSON.parse(response.body) : {}

      case response.code.to_i
      when 200..299 then body
      when 401, 403 then raise Unauthorized, "Render access was denied. Check the API key/permissions."
      when 404 then raise NotFound, "The requested Render resource was not found."
      else raise Error, "Render could not complete that request (#{response.code})."
      end
    rescue JSON::ParserError
      raise Error, "Render returned an unexpected response. Please try again."
    end

    def escape_path(value)
      ERB::Util.url_encode(value.to_s)
    end
  end
end
