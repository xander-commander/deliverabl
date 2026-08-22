require "base64"
require "json"
require "net/http"
require "openssl"

module Github
  class Client
    API_URL = "https://api.github.com"
    OAUTH_TOKEN_URL = "https://github.com/login/oauth/access_token"
    API_VERSION = "2022-11-28"

    class Error < StandardError; end
    class ConfigurationError < Error; end
    class Unauthorized < Error; end
    class RepositoryNameTaken < Error; end
    class PermissionDenied < Error; end
    class NotFound < Error; end
    class MergeConflict < Error; end

    def initialize(config: Rails.application.config.x.github)
      @config = config
    end

    def configured?
      [ config.app_id, config.app_slug, config.client_id, config.client_secret, config.private_key ].all?(&:present?)
    end

    def installation_url(state:)
      ensure_configured!
      "https://github.com/apps/#{ERB::Util.url_encode(config.app_slug)}/installations/new?#{URI.encode_www_form(state: state)}"
    end

    def authorization_url(state:)
      ensure_configured!
      "https://github.com/login/oauth/authorize?#{URI.encode_www_form(client_id: config.client_id, state: state, prompt: "select_account")}"
    end

    def exchange_code(code)
      oauth_request(code: code)
    end

    def refresh_user_token(refresh_token)
      oauth_request(grant_type: "refresh_token", refresh_token: refresh_token)
    end

    def revoke_authorization(access_token)
      ensure_configured!
      uri = URI.join(API_URL, "/applications/#{escape_path(config.client_id)}/grant")
      request = Net::HTTP::Delete.new(uri)
      request["Accept"] = "application/vnd.github+json"
      request["X-GitHub-Api-Version"] = API_VERSION
      request["Content-Type"] = "application/json"
      request.basic_auth(config.client_id, config.client_secret)
      request.body = JSON.generate(access_token: access_token)
      response = Net::HTTP.start(uri.hostname, uri.port, use_ssl: true, open_timeout: 5, read_timeout: 15) { |http| http.request(request) }
      parse_response(response)
    rescue SocketError, Timeout::Error, Errno::ECONNREFUSED
      raise Error, "GitHub is unavailable right now. Please try again."
    end

    def installation(installation_id)
      request(:get, "/app/installations/#{Integer(installation_id)}", token: app_jwt)
    end

    def verify_installation_for_user!(installation_id, user_token)
      installations = user_installations(user_token)
      installations.find { |item| item.fetch("id").to_i == installation_id.to_i } || raise(PermissionDenied, "That GitHub installation is not available to this account.")
    end

    def user_installations(user_token)
      request(:get, "/user/installations?per_page=100", token: user_token).fetch("installations")
    end

    def repositories(installation)
      request(:get, "/installation/repositories?per_page=100", token: installation_token(installation)).fetch("repositories")
    rescue Unauthorized
      installation.mark_revoked!
      raise
    end

    def create_repository(installation, name)
      payload = { name: name, private: true, auto_init: false }
      if installation.account_type == "Organization"
        request(:post, "/orgs/#{escape_path(installation.account_login)}/repos", token: installation_token(installation), body: payload)
      else
        request(:post, "/user/repos", token: valid_user_token(installation), body: payload)
      end
    rescue Unauthorized
      installation.mark_revoked!
      raise
    end

    def repository(installation, owner, name)
      request(:get, "/repos/#{escape_path(owner)}/#{escape_path(name)}", token: installation_token(installation))
    end

    def repository_file(installation, owner, name, path)
      request(:get, "/repos/#{escape_path(owner)}/#{escape_path(name)}/contents/#{escape_path(path)}", token: installation_token(installation))
    rescue Unauthorized
      installation.mark_revoked!
      raise
    end

    def create_file(installation, owner, name, path, content:, message:, sha: nil)
      body = { message: message, content: Base64.strict_encode64(content) }
      body[:sha] = sha if sha.present?

      request(
        :put,
        "/repos/#{escape_path(owner)}/#{escape_path(name)}/contents/#{escape_path(path)}",
        token: installation_token(installation),
        body: body
      )
    rescue Unauthorized
      installation.mark_revoked!
      raise
    end

    # A fresh, short-lived, repo-scoped token for one build session. This is the
    # only mechanism that hands credentials to an isolated build environment —
    # never a durable/unrestricted GitHub credential.
    def scoped_installation_token(installation)
      installation_token(installation)
    rescue Unauthorized
      installation.mark_revoked!
      raise
    end

    def create_codespace(installation, owner, name, branch:)
      request(
        :post,
        "/repos/#{escape_path(owner)}/#{escape_path(name)}/codespaces",
        token: installation_token(installation),
        body: { ref: branch }
      )
    rescue Unauthorized
      installation.mark_revoked!
      raise
    end

    def codespace(installation, codespace_name)
      request(:get, "/user/codespaces/#{escape_path(codespace_name)}", token: installation_token(installation))
    rescue Unauthorized
      installation.mark_revoked!
      raise
    end

    # Auto-merges a review branch into the repo's default branch once its work
    # has passed automated tests and independent QA — the trigger that lets a
    # Railway service linked to this repo pick up the change on its own.
    # Returns :merged, or :already_up_to_date if base already contains head.
    def merge_branch(installation, owner, name, base:, head:)
      result = request(
        :post,
        "/repos/#{escape_path(owner)}/#{escape_path(name)}/merges",
        token: installation_token(installation),
        body: { base: base, head: head, commit_message: "Deliverabl: merge #{head} into #{base}" }
      )
      result.present? ? :merged : :already_up_to_date
    rescue Unauthorized
      installation.mark_revoked!
      raise
    end

    # The commit a branch currently points at — used right after a merge to
    # record "this is the state we just shipped," so it can be rolled back to
    # later even though the branch itself will keep moving forward.
    def branch_head_sha(installation, owner, name, branch:)
      response = request(:get, "/repos/#{escape_path(owner)}/#{escape_path(name)}/git/ref/heads/#{escape_path(branch)}", token: installation_token(installation))
      response.dig("object", "sha")
    rescue Unauthorized
      installation.mark_revoked!
      raise
    end

    # Force-moves a branch to point at an earlier commit — a rollback. Unlike
    # merge_branch this is NOT a fast-forward: history after `sha` is left
    # dangling (still reachable by its own SHA, just no longer on the branch),
    # which is exactly what "revert to how it looked before" means here.
    def update_branch_ref(installation, owner, name, branch:, sha:)
      request(
        :patch,
        "/repos/#{escape_path(owner)}/#{escape_path(name)}/git/refs/heads/#{escape_path(branch)}",
        token: installation_token(installation),
        body: { sha: sha, force: true }
      )
    rescue Unauthorized
      installation.mark_revoked!
      raise
    end

    def stop_codespace(installation, codespace_name)
      request(:post, "/user/codespaces/#{escape_path(codespace_name)}/stop", token: installation_token(installation))
    rescue Unauthorized
      installation.mark_revoked!
      raise
    end

    def delete_codespace(installation, codespace_name)
      request(:delete, "/user/codespaces/#{escape_path(codespace_name)}", token: installation_token(installation))
    rescue Unauthorized
      installation.mark_revoked!
      raise
    end

    private

    attr_reader :config

    def installation_token(installation)
      response = request(:post, "/app/installations/#{installation.installation_id}/access_tokens", token: app_jwt)
      response.fetch("token")
    end

    def valid_user_token(installation)
      token = installation.user_access_token
      return token if token.present? && (installation.user_access_token_expires_at.blank? || installation.user_access_token_expires_at > 2.minutes.from_now)
      raise Unauthorized, "Reconnect GitHub to continue." if installation.refresh_token.blank?

      refreshed = refresh_user_token(installation.refresh_token)
      persist_user_credentials(installation, refreshed)
      installation.user_access_token
    end

    def persist_user_credentials(installation, response)
      installation.update!(
        user_access_token: response.fetch("access_token"),
        refresh_token: response["refresh_token"].presence || installation.refresh_token,
        user_access_token_expires_at: expires_at(response["expires_in"]),
        refresh_token_expires_at: expires_at(response["refresh_token_expires_in"])
      )
    end

    def oauth_request(parameters)
      ensure_configured!
      uri = URI(OAUTH_TOKEN_URL)
      request = Net::HTTP::Post.new(uri)
      request["Accept"] = "application/json"
      request.set_form_data(parameters.merge(client_id: config.client_id, client_secret: config.client_secret))
      response = Net::HTTP.start(uri.hostname, uri.port, use_ssl: true, open_timeout: 5, read_timeout: 15) { |http| http.request(request) }
      parse_response(response)
    rescue SocketError, Timeout::Error, Errno::ECONNREFUSED
      raise Error, "GitHub is unavailable right now. Please try again."
    end

    def request(method, path, token:, body: nil)
      uri = URI.join(API_URL, path)
      request = Net::HTTP.const_get(method.to_s.capitalize).new(uri)
      request["Accept"] = "application/vnd.github+json"
      request["Authorization"] = "Bearer #{token}"
      request["X-GitHub-Api-Version"] = API_VERSION
      request["User-Agent"] = "Deliverabl-Builder"
      if body
        request["Content-Type"] = "application/json"
        request.body = JSON.generate(body)
      end
      response = Net::HTTP.start(uri.hostname, uri.port, use_ssl: true, open_timeout: 5, read_timeout: 15) { |http| http.request(request) }
      parse_response(response)
    rescue SocketError, Timeout::Error, Errno::ECONNREFUSED
      raise Error, "GitHub is unavailable right now. Please try again."
    end

    def parse_response(response)
      body = response.body.present? ? JSON.parse(response.body) : {}
      raise PermissionDenied, "GitHub authorization was canceled or could not be completed. Please try again." if body["error"].present?

      case response.code.to_i
      when 200..299 then body
      when 401 then raise Unauthorized, "GitHub access has expired or was revoked. Reconnect and try again."
      when 403 then raise PermissionDenied, "GitHub did not allow that action. Check the app’s repository access and try again."
      when 404 then raise NotFound, "The requested GitHub resource was not found."
      when 409 then raise MergeConflict, "GitHub could not automatically merge these changes — they conflict with existing code."
      when 422
        duplicate = Array(body["errors"]).any? { |item| item.is_a?(Hash) && item["code"] == "already_exists" }
        raise RepositoryNameTaken, "That repository name is already in use. Try another name." if duplicate

        raise Error, "GitHub could not create that repository. Check the name and account policy, then try again."
      else raise Error, "GitHub could not complete that request. Please try again."
      end
    rescue JSON::ParserError
      raise Error, "GitHub returned an unexpected response. Please try again."
    end

    def app_jwt
      ensure_configured!
      now = Time.current.to_i
      header = base64url(JSON.generate(alg: "RS256", typ: "JWT"))
      payload = base64url(JSON.generate(iat: now - 60, exp: now + 9.minutes.to_i, iss: config.app_id.to_s))
      signing_input = "#{header}.#{payload}"
      key = OpenSSL::PKey::RSA.new(config.private_key.to_s.gsub("\\n", "\n"))
      "#{signing_input}.#{base64url(key.sign(OpenSSL::Digest::SHA256.new, signing_input))}"
    rescue OpenSSL::PKey::RSAError
      raise ConfigurationError, "GitHub is not configured correctly."
    end

    def base64url(value)
      Base64.urlsafe_encode64(value, padding: false)
    end

    def escape_path(value)
      ERB::Util.url_encode(value.to_s)
    end

    def expires_at(seconds)
      seconds.present? ? Time.current + seconds.to_i.seconds : nil
    end

    def ensure_configured!
      raise ConfigurationError, "GitHub connection is not configured yet." unless configured?
    end
  end
end
