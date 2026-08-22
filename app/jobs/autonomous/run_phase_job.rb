class Autonomous::RunPhaseJob < ApplicationJob
  queue_as :default

  # Maps AutonomousBuild#state => phase handler class. States without a real handler
  # yet fall back to Autonomous::Phases::NoOpPhase, which just advances immediately.
  PHASE_HANDLERS = Hash.new(Autonomous::Phases::NoOpPhase).merge(
    "preparing" => Autonomous::Phases::Preparing,
    "researching_product_category" => Autonomous::Phases::ResearchProductCategory,
    "generating_requirements" => Autonomous::Phases::GenerateRequirements,
    "planning" => Autonomous::Phases::Planning,
    "building" => Autonomous::Phases::Building,
    "verifying_step" => Autonomous::Phases::VerifyingStep,
    "saving_step" => Autonomous::Phases::SavingStep,
    "preparing_sample_experience" => Autonomous::Phases::PreparingSampleExperience,
    "refreshing_product_presentation" => Autonomous::Phases::RefreshingProductPresentation,
    "deploying" => Autonomous::Phases::Deploying,
    "final_verification" => Autonomous::Phases::FinalVerification
  )

  WAIT_DELAY = 5.seconds
  BUDGETED_STATES = %w[planning building verifying_step].freeze

  def perform(autonomous_build_id)
    build = AutonomousBuild.find(autonomous_build_id)
    return if build.ready? || build.blocked? || build.failed?

    if BUDGETED_STATES.include?(build.state) && build.budget_exhausted?
      build.block!(reason: "budget_exhausted")
      return
    end

    result = PHASE_HANDLERS[build.state].new(build).call

    case result
    when :advance
      advance(build)
    when :loop_milestone
      loop_milestone(build)
    when :retry
      retry_or_block(build)
    when :wait
      Autonomous::RunPhaseJob.set(wait: WAIT_DELAY).perform_later(build.id)
    when :pause
      # State already reflects reality; something external (a controller action, or
      # the customer finishing an existing manual step) must resume the chain.
      nil
    end
  rescue ActiveRecord::RecordNotFound
    nil
  end

  private

  # A paid Step only needs implementation, testing, independent verification, the
  # deploy that saving_step's merge already triggers, and post-deployment
  # verification — never the one-time initial-build polish phases.
  FIX_REBUILD_SKIPPED_STATES = %w[preparing_sample_experience refreshing_product_presentation deploying].freeze

  def advance(build)
    build.advance_to!(next_lifecycle_state(build))
    Autonomous::RunPhaseJob.perform_later(build.id) unless build.ready?
  end

  def next_lifecycle_state(build)
    index = AutonomousBuild::LIFECYCLE.index(build.state)
    loop do
      index += 1
      candidate = AutonomousBuild::LIFECYCLE[index]
      break candidate unless build.fix_rebuild? && FIX_REBUILD_SKIPPED_STATES.include?(candidate)
    end
  end

  # A milestone was saved and pushed, and at least one incomplete milestone remains —
  # jump straight back to "building" instead of advancing forward through LIFECYCLE,
  # so the full multi-milestone roadmap runs without a human clicking "continue"
  # between milestones. current_milestone resets to :unset so Building's own
  # target_milestone lookup picks the next incomplete one.
  def loop_milestone(build)
    build.advance_to!("building", current_milestone: nil)
    Autonomous::RunPhaseJob.perform_later(build.id)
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
