module Autonomous
  module Phases
    # The completion gate: a build only reaches `ready` after RunFinalAudit — real
    # browser-level verification of the actual deployed URL, never a trust of local
    # test output or the coding agent's own completion claims — passes. A failed
    # audit retries (bounded by RETRY_LIMITS["final_verification"]); it never
    # advances on a partial or unavailable check.
    class FinalVerification
      def initialize(build)
        @build = build
      end

      def call
        deployment = @build.deployment
        return :retry if deployment.blank? || !deployment.live? || deployment.url.blank?

        result = Autonomous::RunFinalAudit.new(build: @build).call
        return :retry unless result[:passed]

        @build.update!(ready_at: Time.current)
        Autonomous::NotifyCustomer.new(@build).call
        :advance
      end
    end
  end
end
