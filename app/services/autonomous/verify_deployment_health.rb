require "net/http"

module Autonomous
  # Minimal Phase-8 health check: the deployed URL responds without a server error.
  # Deliberately shallow — real workflow-level verification (login, key user flows,
  # sample-account checks) is deployed-browser QA (Phase 9's RunFinalAudit), not this.
  # This only answers "did the deploy actually come up," which is what gates
  # deployed_at/deployment_health_checked_at before final QA can run at all.
  class VerifyDeploymentHealth
    def initialize(url:)
      @url = url
    end

    def call
      uri = URI(@url)
      response = Net::HTTP.start(uri.hostname, uri.port, use_ssl: uri.scheme == "https", open_timeout: 5, read_timeout: 15) do |http|
        http.request(Net::HTTP::Get.new(uri))
      end
      response.code.to_i.between?(200, 399)
    rescue SocketError, Timeout::Error, Errno::ECONNREFUSED, OpenSSL::SSL::SSLError
      false
    end
  end
end
