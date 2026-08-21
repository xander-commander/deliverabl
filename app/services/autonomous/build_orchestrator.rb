module Autonomous
  class BuildOrchestrator
    def self.start!(project)
      project.update!(autonomous_build_enabled: true) unless project.autonomous_build_enabled?
      build = project.autonomous_build || project.create_autonomous_build!(
        state: :preparing,
        phase_started_at: Time.current,
        phase_updated_at: Time.current
      )
      Autonomous::RunPhaseJob.perform_later(build.id)
      build
    end
  end
end
