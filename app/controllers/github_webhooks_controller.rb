class GithubWebhooksController < ApplicationController
  skip_forgery_protection

  def create
    secret = Rails.application.config.x.github.webhook_secret
    return head :service_unavailable if secret.blank?
    return head :unauthorized unless valid_signature?(secret)

    payload = JSON.parse(request.raw_post)
    if request.headers["X-GitHub-Event"] == "installation"
      GithubInstallation.where(installation_id: payload.dig("installation", "id")).find_each do |installation|
        case payload["action"]
        when "deleted", "suspend" then installation.mark_revoked!
        when "unsuspend" then installation.update!(revoked_at: nil)
        end
      end
    end
    head :no_content
  rescue JSON::ParserError
    head :bad_request
  end

  private

  def valid_signature?(secret)
    supplied = request.headers["X-Hub-Signature-256"].to_s
    expected = "sha256=#{OpenSSL::HMAC.hexdigest("SHA256", secret, request.raw_post)}"
    supplied.bytesize == expected.bytesize && ActiveSupport::SecurityUtils.secure_compare(supplied, expected)
  end
end
