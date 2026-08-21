module Autonomous
  module Phases
    # Reserves sample-login credentials for this project so a customer (or later,
    # final QA against the deployed app) can see the built application working
    # without creating a real account. Deliberately no coding-agent loop here —
    # actually creating that user inside the running app, and verifying login,
    # requires a deployed application to log into, which doesn't exist until a
    # later phase (deploying/final_verification, not yet built).
    class PreparingSampleExperience
      def initialize(build)
        @build = build
      end

      def call
        Secrets::ProjectSampleAccount.fetch_or_create!(@build.project)
        @build.update!(sample_account_created_at: Time.current) if @build.sample_account_created_at.blank?
        :advance
      end
    end
  end
end
