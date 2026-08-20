module Autonomous
  module Phases
    # First real phase handler: independent of deployment, every autonomous build gets
    # its own Rails master key provisioned up front (see Secrets::ProjectMasterKey).
    class Preparing
      def initialize(build)
        @build = build
      end

      def call
        Secrets::ProjectMasterKey.fetch_or_create!(@build.project)
        :advance
      rescue StandardError => error
        Rails.logger.warn(event: "autonomous_build_preparing_failed", autonomous_build_id: @build.id, error_class: error.class.name)
        :retry
      end
    end
  end
end
