class Autonomous::RunPhaseJob < ApplicationJob
  queue_as :default

  # Maps AutonomousBuild#state => phase handler class. States without a real handler
  # yet fall back to Autonomous::Phases::NoOpPhase, which just advances immediately.
  PHASE_HANDLERS = Hash.new(Autonomous::Phases::NoOpPhase).merge(
    "preparing" => Autonomous::Phases::Preparing
  )

  def perform(autonomous_build_id)
    build = AutonomousBuild.find(autonomous_build_id)
    return if build.ready? || build.blocked? || build.failed?

    result = PHASE_HANDLERS[build.state].new(build).call

    case result
    when :advance
      advance(build)
    when :retry
      retry_or_block(build)
    end
  rescue ActiveRecord::RecordNotFound
    nil
  end

  private

  def advance(build)
    next_state = AutonomousBuild::LIFECYCLE[AutonomousBuild::LIFECYCLE.index(build.state) + 1]
    build.advance_to!(next_state)
    Autonomous::RunPhaseJob.perform_later(build.id) unless build.ready?
  end

  def retry_or_block(build)
    build.record_attempt_failure!("#{build.state}_retry")
    if build.exhausted_retries?
      build.block!(reason: "#{build.state}_failed")
    else
      Autonomous::RunPhaseJob.perform_later(build.id)
    end
  end
end
