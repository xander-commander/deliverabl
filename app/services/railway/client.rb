require "json"
require "net/http"

module Railway
  # OAuth ("Login with Railway") helper — same house style as Github::Client: raw
  # Net::HTTP, no SDK gem. This only covers the OAuth connect flow (authorize,
  # exchange, refresh, revoke); the actual provisioning API (creating services/
  # databases once connected) is Railway's GraphQL API and is a separate, later
  # piece of work — see the plan doc's Railway migration notes.
  class Client
    AUTHORIZE_URL = "https://backboard.railway.com/oauth/auth"
    TOKEN_URL = "https://backboard.railway.com/oauth/token"

    class Error < StandardError; end
    class ConfigurationError < Error; end
    class Unauthorized < Error; end

    # openid is mandatory; offline_access + the consent prompt is what actually
    # gets us a refresh_token back (docs.railway.com/integrations/oauth/scopes-and-user-consent).
    # workspace:member lets the connected workspace be used to provision projects.
    SCOPES = "openid email profile offline_access workspace:member".freeze

    def initialize(config: Rails.application.config.x.railway_oauth)
      @config = config
    end

    def configured?
      config.client_id.present? && config.client_secret.present? && config.redirect_uri.present?
    end

    def authorization_url(state:)
      ensure_configured!
      params = {
        response_type: "code", client_id: config.client_id, redirect_uri: config.redirect_uri,
        scope: SCOPES, state: state, prompt: "consent"
      }
      "#{AUTHORIZE_URL}?#{URI.encode_www_form(params)}"
    end

    def exchange_code(code)
      token_request(grant_type: "authorization_code", code: code, redirect_uri: config.redirect_uri)
    end

    def refresh_access_token(refresh_token)
      token_request(grant_type: "refresh_token", refresh_token: refresh_token)
    end

    private

    attr_reader :config

    def ensure_configured!
      raise ConfigurationError, "Railway OAuth is not configured (missing client id/secret/redirect uri)." unless configured?
    end

    def token_request(body)
      ensure_configured!
      uri = URI(TOKEN_URL)
      request = Net::HTTP::Post.new(uri)
      request["Accept"] = "application/json"
      request["Content-Type"] = "application/x-www-form-urlencoded"
      request.basic_auth(config.client_id, config.client_secret)
      request.body = URI.encode_www_form(body)
      response = Net::HTTP.start(uri.hostname, uri.port, use_ssl: true, open_timeout: 5, read_timeout: 15) { |http| http.request(request) }
      parse_response(response)
    rescue SocketError, Timeout::Error, Errno::ECONNREFUSED
      raise Error, "Railway is unavailable right now. Please try again."
    end

    def parse_response(response)
      body = response.body.present? ? JSON.parse(response.body) : {}

      case response.code.to_i
      when 200..299 then body
      when 401, 403 then raise Unauthorized, "Railway access was denied or has expired. Reconnect and try again."
      else raise Error, "Railway could not complete that request (#{response.code})."
      end
    rescue JSON::ParserError
      raise Error, "Railway returned an unexpected response. Please try again."
    end
  end
end
